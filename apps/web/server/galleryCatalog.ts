import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
import { MATERIAL_DESCRIPTION_LIMIT } from "../shared/gallery";
import type { GalleryMaterial, GalleryMaterialsResponse, MaterialCategory } from "../shared/types";
import { AppError } from "./errors";

interface IndexedFile {
  relative_path: string;
  collection: string;
  variant: string;
  content_type: string;
  byte_size: number;
  sha256: string;
}

export interface BuiltinMaterial {
  material: GalleryMaterial;
  original: IndexedFile;
  originalUrl: string;
}

export interface BuiltinCatalog {
  status: GalleryMaterialsResponse["builtinStatus"];
  imageOrigin?: string;
  entries: Map<string, BuiltinMaterial>;
}

const INDEX_GROUPS: Record<MaterialCategory, readonly string[]> = {
  person: ["portrait"], pose: ["pose"], costume: ["costume", "costume_shisei"],
};
const MEDIA_TYPES = new Set(["image/png", "image/jpeg", "image/webp", "image/gif"]);
const SENSITIVE_POSES = new Set(["全身单人・性感系", "双人缠绵"]);
const SENSITIVE_COSTUMES = new Set(["内衣・睡衣", "性感穿搭"]);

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
  if (!indexFile && !metadataDir) return { status: "unconfigured", entries };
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
    function asset(value: unknown, category: MaterialCategory, variant: string) {
      const file = byPath.get(text(value).replace(/^\//, ""));
      return file && INDEX_GROUPS[category].includes(file.collection) && file.variant === variant
        && MEDIA_TYPES.has(file.content_type) && Number.isSafeInteger(file.byte_size) && file.byte_size > 0
        && /^[a-f0-9]{64}$/.test(file.sha256) ? file : undefined;
    }
    function add(category: MaterialCategory, item: Record<string, unknown>, name: string, description: string, sensitive = false) {
      const original = asset(item.原图, category, "image") ?? asset(item.预览图, category, "image");
      if (!original || !name) return;
      const originalUrl = urlOf(original);
      const thumbnail = asset(item.缩略图, category, "thumbnail");
      const id = `builtin:${category}:${original.relative_path}`;
      entries.set(id, { original, originalUrl, material: {
        id, category, source: "builtin", name: name.slice(0, 100), description: description.slice(0, MATERIAL_DESCRIPTION_LIMIT),
        thumbnailUrl: thumbnail ? urlOf(thumbnail) : originalUrl, ...(sensitive ? { sensitive } : {}),
      } });
    }
    for (const row of metadata(metadataDir, "portrait-zh.json")) {
      const title = text(row.标题);
      add("person", row, title, [row.分区, row.发长, row.发型名称].map(text).filter(Boolean).join(" · ") || title);
    }
    for (const row of metadata(metadataDir, "pose-zh.json")) {
      const title = text(row.姿势名称);
      const name = [title, text(row.角度)].filter(Boolean).join(" · ");
      add("pose", row, name, [row.体系, row.分类, row.角度].map(text).filter(Boolean).join(" · "), SENSITIVE_POSES.has(text(row.体系)));
    }
    for (const file of ["costume-zh.json", "costume-shisei-zh.json"]) {
      for (const row of metadata(metadataDir, file)) {
        const title = text(row.服装名称);
        const tags = Array.isArray(row.标签) ? row.标签.map(text).filter(Boolean).join("、") : "";
        const description = [text(row.分类), tags, text(row.关键词)].filter(Boolean).join(" · ") || title;
        const sensitive = Boolean(row.敏感) || SENSITIVE_COSTUMES.has(text(row.分类));
        const views = Array.isArray(row.views) ? row.views.flatMap((value) => { const view = record(value); return view ? [view] : []; }) : [];
        if (views.length) {
          for (const view of views) add("costume", view, [title, text(view.label)].filter(Boolean).join(" · "), description, sensitive);
        } else add("costume", row, title, description, sensitive);
      }
    }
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
    const response = await fetch(entry.originalUrl, { redirect: "error", signal: AbortSignal.timeout(25_000) });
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
