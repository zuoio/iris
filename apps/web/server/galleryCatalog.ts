import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import { MATERIAL_DESCRIPTION_LIMIT } from "../shared/gallery";
import type { GalleryFilterField, GalleryMaterial, GalleryMaterialsResponse, MaterialCategory } from "../shared/types";
import { AppError } from "./errors";

interface IndexedFile {
  relative_path: string;
  collection: string;
  variant: string;
  content_type: string;
  byte_size: number;
  sha256: string;
}

export interface CatalogMaterial {
  material: GalleryMaterial;
  sensitive?: boolean;
  groupId: string;
  groupName: string;
  code?: string;
  facets: Partial<Record<GalleryFilterField, readonly string[]>>;
  searchText: string;
}

export interface BuiltinMaterial extends CatalogMaterial {
  original: IndexedFile;
}

export interface BuiltinCatalog {
  status: GalleryMaterialsResponse["builtinStatus"];
  imageOrigin?: string;
  entries: Map<string, BuiltinMaterial>;
}

const MEDIA_TYPES = new Set(["image/png", "image/jpeg", "image/webp", "image/gif"]);
const DEPTH_EXTENSION = /\.(png|jpe?g|webp)$/i;

function depthPath(value: unknown, directory: "img" | "thumbs") {
  const source = text(value).replace(/^\//, "");
  if (!source.startsWith(`${directory}/`) || !DEPTH_EXTENSION.test(source)) return "";
  return `${directory}/depth/${source.slice(directory.length + 1).replace(DEPTH_EXTENSION, ".webp")}`;
}

function text(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

function record(value: unknown): Record<string, unknown> | undefined {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : undefined;
}

function metadata(directory: string, file: string): Record<string, unknown>[] {
  const contents: unknown = JSON.parse(readFileSync(path.join(directory, file), "utf8"));
  if (!Array.isArray(contents)) throw new Error("Invalid gallery metadata");
  return contents.flatMap((entry) => { const item = record(entry); return item ? [item] : []; });
}

export function openBuiltinCatalog(indexFile?: string, metadataDir?: string): BuiltinCatalog {
  const entries = new Map<string, BuiltinMaterial>();
  // Use a matched pair: never combine a partial override with the bundled catalog.
  if (!indexFile && !metadataDir) {
    metadataDir = path.resolve(import.meta.dirname, "../resources/gallery");
    if (!existsSync(metadataDir)) return { status: "unconfigured", entries };
    indexFile = path.join(metadataDir, "pose-gallery.sqlite");
  }
  if (!indexFile || !metadataDir) return { status: "unavailable", entries };
  let db: DatabaseSync | undefined;
  try {
    db = new DatabaseSync(indexFile, { readOnly: true });
    const source = db.prepare("SELECT public_base_url, object_prefix FROM gallery_source WHERE id = 1").get();
    if (typeof source?.public_base_url !== "string" || typeof source.object_prefix !== "string") throw new Error("Missing gallery source");
    const base = new URL(source.public_base_url);
    if (base.protocol !== "https:" || !/^[a-z0-9.-]+$/i.test(base.hostname) || base.username || base.password || base.search || base.hash) throw new Error("Invalid gallery base");
    const prefix = source.object_prefix.replace(/\/+$/, "").split("/");
    if (!prefix.every((segment) => /^[a-zA-Z0-9._-]+$/.test(segment) && segment !== "." && segment !== "..")) throw new Error("Invalid gallery prefix");
    const indexed = db.prepare("SELECT relative_path, collection, variant, content_type, byte_size, sha256 FROM gallery_asset")
      .all() as unknown as IndexedFile[];
    const byPath = new Map(indexed.map((file) => [file.relative_path, file]));
    const urlOf = (file: IndexedFile) => {
      const parts = file.relative_path.split("/");
      if (parts.some((part) => !part || part === "." || part === ".." || /[\\\u0000-\u001f\u007f]/.test(part))) throw new Error("Invalid gallery key");
      return `${base.origin}${base.pathname.replace(/\/+$/, "")}/${[...prefix, ...parts].map(encodeURIComponent).join("/")}`;
    };
    function asset(value: unknown, collection: string, variant: string) {
      const file = byPath.get(text(value).replace(/^\//, ""));
      return file && file.collection === collection && file.variant === variant
        && MEDIA_TYPES.has(file.content_type) && Number.isSafeInteger(file.byte_size) && file.byte_size > 0
        && /^[a-f0-9]{64}$/.test(file.sha256) ? file : undefined;
    }
    function add(input: Omit<BuiltinMaterial, "original" | "material"> & {
      category: MaterialCategory; collection: string; originalPath: unknown; thumbnailPath: unknown;
      description: string; view?: string; poseImage?: GalleryMaterial["poseImage"]; hairDescription?: string;
    }) {
      const { category, collection, originalPath, thumbnailPath, groupId, groupName, description, view, poseImage, hairDescription, facets, searchText, code } = input;
      const original = asset(originalPath, collection, "image");
      if (!original || !groupName) return;
      const originalUrl = urlOf(original);
      const thumbnail = asset(thumbnailPath, collection, "thumbnail");
      const id = `builtin:${category}:${original.relative_path}`;
      const name = [groupName, view].filter(Boolean).join(" · ").slice(0, 100);
      entries.set(id, { sensitive: input.sensitive, original, groupId, groupName: groupName.slice(0, 100), code, facets, searchText, material: {
        id, category, source: "builtin", name, description: description.slice(0, MATERIAL_DESCRIPTION_LIMIT), view, poseImage,
        hairDescription, originalUrl, thumbnailUrl: thumbnail ? urlOf(thumbnail) : originalUrl,
      } });
    }
    for (const row of metadata(metadataDir, "portrait-zh.json")) {
      const title = text(row.标题);
      const [section, hairLength, hairStyle] = [row.分区, row.发长, row.发型名称].map(text);
      add({ sensitive: row.sensitive === true || row.敏感 === true, category: "person", collection: "portrait", originalPath: row.原图, thumbnailPath: row.缩略图,
        groupId: `person:${text(row.id) || text(row.原图)}`, groupName: title, code: text(row.id),
        description: [section, hairLength, hairStyle].filter(Boolean).join(" · ") || title,
        hairDescription: hairStyle && hairStyle !== "标准基础款" ? title : hairLength,
        facets: { section: [section], hairLength: [hairLength], hairStyle: [hairStyle] }, searchText: text(row.检索),
      });
    }
    for (const row of metadata(metadataDir, "pose-zh.json")) {
      const [groupName, system, classification, view, number] = [row.姿势名称, row.体系, row.分类, row.角度, row.姿势编号].map(text);
      const originalPath = row.原图;
      const thumbnailPath = row.缩略图;
      const details = { sensitive: row.sensitive === true || row.敏感 === true || ["全身单人・性感系", "双人缠绵"].includes(system),
        category: "pose" as const, groupName, code: number,
        groupId: `pose:${JSON.stringify([system, number || text(row.id) || text(originalPath)])}`,
        description: [system, classification, view].filter(Boolean).join(" · "), view: view || undefined,
        facets: { system: [system], classification: [classification], view: [view] }, searchText: text(row.检索),
      };
      add({ ...details, collection: "pose", originalPath, thumbnailPath, poseImage: "model" });
      add({ ...details, collection: "pose_depth", originalPath: depthPath(originalPath, "img"),
        thumbnailPath: depthPath(thumbnailPath, "thumbs"), poseImage: "depth" });
    }
    for (const [file, collection, collectionName] of [
      ["costume-zh.json", "costume", "GIA 写实服饰"], ["costume-shisei-zh.json", "costume_shisei", "Shisei 中国历代服饰"],
    ]) {
      for (const row of metadata(metadataDir, file)) {
        const groupName = text(row.服装名称);
        const tags = Array.isArray(row.标签) ? row.标签.map(text).filter(Boolean) : [];
        const classification = text(row.分类);
        const description = [classification, tags.join("、"), text(row.关键词)].filter(Boolean).join(" · ") || groupName;
        const views = Array.isArray(row.views) ? row.views.flatMap((value) => { const view = record(value); return view ? [view] : []; }) : [];
        const groupId = `costume:${collection}:${text(row.id) || text(row.原图) || text(row.预览图)}`;
        for (const item of views.length ? views : [row]) {
          const view = text(item.label) || text(item.角度) || undefined;
          const originalPath = asset(item.原图, collection, "image") ? item.原图 : item.预览图;
          add({ sensitive: [row, item].some((v) => v.sensitive === true || v.敏感 === true) || ["内衣・睡衣", "性感穿搭"].includes(classification),
            category: "costume", collection, originalPath, thumbnailPath: item.缩略图, description, view, groupId, groupName, code: text(row.id),
            facets: { classification: [classification], collection: [collectionName], tag: tags, view: view ? [view] : [] }, searchText: text(row.检索),
          });
        }
      }
    }
    const hidden = new Set([...entries.values()].filter((entry) => entry.sensitive).map((entry) => entry.groupId));
    for (const entry of entries.values()) entry.sensitive = hidden.has(entry.groupId);
    if (!entries.size) throw new Error("Empty gallery catalog");
    return { status: "ready", imageOrigin: base.origin, entries };
  } catch {
    console.warn("[gallery] Built-in materials unavailable; check the index, read URL and metadata configuration.");
    return { status: "unavailable", entries: new Map() };
  } finally {
    db?.close();
  }
}

export async function downloadGalleryImage(entry: BuiltinMaterial, maxBytes: number): Promise<Buffer> {
  const expected = entry.original;
  const unavailable = () => new AppError(502, "GALLERY_IMAGE_UNAVAILABLE", "无法读取预置素材，请重试，或改用其他图片。");
  if (expected.byte_size > maxBytes) throw new AppError(400, "GALLERY_IMAGE_TOO_LARGE", "所选素材超过参考图大小上限，请更换图片。");
  try {
    // The URL is resolved only from the operator-configured read-only index, never from request input.
    const response = await fetch(entry.material.originalUrl, { redirect: "error", signal: AbortSignal.timeout(25_000) });
    if (!response.ok || !response.body || response.headers.get("content-type")?.split(";")[0].trim() !== expected.content_type) {
      await response.body?.cancel();
      throw unavailable();
    }
    const reader = response.body.getReader();
    const chunks: Uint8Array[] = [];
    let bytes = 0;
    try {
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        bytes += value.byteLength;
        if (bytes > expected.byte_size) {
          await reader.cancel();
          throw unavailable();
        }
        chunks.push(value);
      }
    } finally { reader.releaseLock(); }
    const buffer = Buffer.concat(chunks, bytes);
    if (bytes !== expected.byte_size || createHash("sha256").update(buffer).digest("hex") !== expected.sha256) throw unavailable();
    return buffer;
  } catch {
    throw unavailable();
  }
}
