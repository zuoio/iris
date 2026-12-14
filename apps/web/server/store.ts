import { randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { imageSize } from "image-size";
import sharp from "sharp";
import type { QualityId, RatioId, ResolutionId } from "../shared/constants";
import type { ImageRecord, ImageReference } from "../shared/types";
import { IrisDatabase, readLegacyArray } from "./database";
import { AppError } from "./errors";

type StoredImage = Omit<ImageRecord, "url" | "thumbnailUrl"> & {
  thumbnailFilename?: string;
};

type ImageRow = Omit<StoredImage, "references" | "favorite"> & { favorite: number };

interface StoredReference extends Omit<ImageReference, "url"> {
  filename: string;
  createdAt: string;
}

export interface ReferenceFile {
  buffer: Buffer;
  originalName: string;
}

export interface ReferenceForGeneration {
  id: string;
  filename: string;
  mimeType: string;
  buffer: Buffer;
  publicReference: ImageReference;
}

export interface SaveGeneratedInput {
  prompt: string;
  providerId: string;
  providerName: string;
  model: string;
  ratio: RatioId;
  resolution: ResolutionId;
  quality: QualityId;
  buffer: Buffer;
  references: ImageReference[];
  revisedPrompt?: string;
}

interface DetectedImage {
  mimeType: string;
  extension: string;
  width: number;
  height: number;
}

const FORMAT_MAP: Record<string, { mimeType: string; extension: string }> = {
  png: { mimeType: "image/png", extension: "png" },
  jpg: { mimeType: "image/jpeg", extension: "jpg" },
  jpeg: { mimeType: "image/jpeg", extension: "jpg" },
  webp: { mimeType: "image/webp", extension: "webp" },
  gif: { mimeType: "image/gif", extension: "gif" },
  avif: { mimeType: "image/avif", extension: "avif" },
};

function detectImage(buffer: Buffer): DetectedImage | null {
  try {
    const result = imageSize(buffer);
    if (!result.width || !result.height || !result.type) return null;
    const format = FORMAT_MAP[result.type.toLowerCase()];
    if (!format) return null;
    return {
      ...format,
      width: result.width,
      height: result.height,
    };
  } catch {
    return null;
  }
}

async function writeAtomic(targetPath: string, data: Buffer | string): Promise<void> {
  const tempPath = `${targetPath}.tmp-${randomUUID()}`;
  await fs.writeFile(tempPath, data);
  await fs.rename(tempPath, targetPath);
}

function toPublicReference(reference: StoredReference): ImageReference {
  return {
    id: reference.id,
    url: `/files/references/${encodeURIComponent(reference.filename)}`,
    mimeType: reference.mimeType,
    width: reference.width,
    height: reference.height,
    originalName: reference.originalName,
  };
}

function toPublicImage(image: StoredImage): ImageRecord {
  const { thumbnailFilename, ...rest } = image;
  const url = `/files/images/${encodeURIComponent(image.filename)}`;
  return {
    ...rest,
    url,
    thumbnailUrl: thumbnailFilename
      ? `/files/thumbnails/${encodeURIComponent(thumbnailFilename)}`
      : url,
  };
}

async function createThumbnail(buffer: Buffer): Promise<Buffer | null> {
  try {
    return await sharp(buffer, { failOn: "none" })
      .rotate()
      .resize({ width: 960, height: 960, fit: "inside", withoutEnlargement: true })
      .webp({ quality: 82 })
      .toBuffer();
  } catch (error) {
    console.warn("[store] thumbnail generation failed:", (error as Error).message);
    return null;
  }
}

export class LibraryStore {
  readonly imagesDir: string;
  readonly referencesDir: string;
  readonly thumbnailsDir: string;

  constructor(readonly dataDir: string, private readonly db: IrisDatabase) {
    this.imagesDir = path.join(dataDir, "images");
    this.referencesDir = path.join(dataDir, "references");
    this.thumbnailsDir = path.join(dataDir, "thumbnails");
  }

  async init(): Promise<void> {
    await Promise.all([this.imagesDir, this.referencesDir, this.thumbnailsDir].map((dir) => fs.mkdir(dir, { recursive: true })));
    await this.db.importLegacy("references.json", () => readLegacyArray(path.join(this.dataDir, "references.json")), (records) => {
      for (const reference of (records ?? []) as StoredReference[]) this.writeReference(reference);
    });
    await this.db.importLegacy("images.json", () => readLegacyArray(path.join(this.dataDir, "images.json")), (records) => {
      for (const image of (records ?? []) as StoredImage[]) this.writeImage(image);
    });
  }

  private writeReference(reference: StoredReference): void {
    this.db.run("INSERT INTO image_references VALUES (?, ?, ?, ?, ?, ?, ?)", reference.id, reference.filename,
      reference.mimeType, reference.width, reference.height, reference.originalName ?? null, reference.createdAt);
  }

  private writeImage(image: StoredImage): void {
    this.db.run("INSERT INTO images VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      image.id, image.prompt, image.filename, image.thumbnailFilename ?? null, image.mimeType, image.bytes,
      image.width, image.height, image.size, image.ratio, image.resolution, image.quality, image.model,
      image.providerId ?? null, image.providerName ?? null, Number(image.favorite), image.createdAt, image.revisedPrompt ?? null);
    image.references?.forEach((reference, position) => this.db.run(`INSERT INTO image_reference_links
      SELECT ?, id, ? FROM image_references WHERE id = ?`, image.id, position, reference.id));
  }

  getReference(id: string): ImageReference | undefined {
    const row = this.db.get<StoredReference>("SELECT * FROM image_references WHERE id = ?", id);
    return row && toPublicReference(row);
  }

  validateReferences(ids: string[]): void {
    for (const id of ids) {
      if (!this.getReference(id)) throw new AppError(400, "REFERENCE_NOT_FOUND", "参考图不存在或已失效，请重新上传。");
    }
  }

  async addReferences(files: ReferenceFile[], onSaved?: (references: ImageReference[]) => void): Promise<ImageReference[]> {
    if (files.length === 0) {
      throw new AppError(400, "NO_FILES", "请选择至少一张参考图。");
    }

    const prepared = files.map((file) => {
      const detected = detectImage(file.buffer);
      if (!detected) {
        throw new AppError(400, "INVALID_IMAGE", "参考图格式无法识别，请使用 PNG、JPG、WebP 或 GIF。");
      }
      return { file, detected };
    });

    const newRecords: StoredReference[] = [];
    const writtenPaths: string[] = [];

    try {
      for (const { file, detected } of prepared) {
        const id = randomUUID();
        const filename = `${id}.${detected.extension}`;
        await writeAtomic(path.join(this.referencesDir, filename), file.buffer);
        writtenPaths.push(path.join(this.referencesDir, filename));
        newRecords.push({
          id,
          filename,
          mimeType: detected.mimeType,
          width: detected.width,
          height: detected.height,
          originalName: file.originalName.slice(0, 180),
          createdAt: new Date().toISOString(),
        });
      }

      this.db.transaction(() => {
        newRecords.forEach((record) => this.writeReference(record));
        onSaved?.(newRecords.map(toPublicReference));
      });
    } catch (error) {
      await Promise.all(writtenPaths.map((file) => fs.unlink(file).catch(() => undefined)));
      throw error;
    }

    return newRecords.map(toPublicReference);
  }

  async getReferencesForGeneration(ids: string[]): Promise<ReferenceForGeneration[]> {
    if (ids.length === 0) return [];
    const uniqueIds = [...new Set(ids)];
    const result: ReferenceForGeneration[] = [];

    for (const id of uniqueIds) {
      const reference = this.db.get<StoredReference>("SELECT * FROM image_references WHERE id = ?", id);
      if (!reference) {
        throw new AppError(400, "REFERENCE_NOT_FOUND", "参考图不存在或已失效，请重新上传。");
      }
      try {
        const buffer = await fs.readFile(path.join(this.referencesDir, reference.filename));
        result.push({
          id: reference.id,
          filename: reference.filename,
          mimeType: reference.mimeType,
          buffer,
          publicReference: toPublicReference(reference),
        });
      } catch {
        throw new AppError(400, "REFERENCE_MISSING", "参考图文件已丢失，请重新上传。");
      }
    }

    return result;
  }

  async saveGeneratedImage(input: SaveGeneratedInput, completeJob: (imageId: string) => void): Promise<ImageRecord> {
    const detected = detectImage(input.buffer);
    if (!detected) {
      throw new AppError(502, "INVALID_UPSTREAM_IMAGE", "图像服务返回了无法识别的图片格式。");
    }

    const id = randomUUID();
    const filename = `${id}.${detected.extension}`;
    const targetPath = path.join(this.imagesDir, filename);
    await writeAtomic(targetPath, input.buffer);

    const thumbnail = await createThumbnail(input.buffer);
    let thumbnailFilename: string | undefined;
    let thumbnailPath: string | null = null;
    if (thumbnail) {
      const candidateFilename = `${id}.webp`;
      const candidatePath = path.join(this.thumbnailsDir, candidateFilename);
      try {
        await writeAtomic(candidatePath, thumbnail);
        thumbnailFilename = candidateFilename;
        thumbnailPath = candidatePath;
      } catch (error) {
        console.warn("[store] could not persist thumbnail:", (error as Error).message);
      }
    }

    const stored: StoredImage = {
      id,
      prompt: input.prompt,
      filename,
      mimeType: detected.mimeType,
      bytes: input.buffer.byteLength,
      width: detected.width,
      height: detected.height,
      size: `${detected.width}x${detected.height}`,
      ratio: input.ratio,
      resolution: input.resolution,
      quality: input.quality,
      model: input.model,
      providerId: input.providerId,
      providerName: input.providerName,
      favorite: false,
      createdAt: new Date().toISOString(),
      references: input.references,
      revisedPrompt: input.revisedPrompt,
      thumbnailFilename,
    };

    try {
      // The library row and its job result must become visible together.
      this.db.transaction(() => {
        this.writeImage(stored);
        completeJob(id);
      });
    } catch (error) {
      await fs.unlink(targetPath).catch(() => undefined);
      if (thumbnailPath) await fs.unlink(thumbnailPath).catch(() => undefined);
      throw error;
    }

    return toPublicImage(stored);
  }

  async listImages(options: {
    favorite?: boolean;
    query?: string;
    sort?: "newest" | "oldest";
    offset: number;
    limit: number;
  }): Promise<{ items: ImageRecord[]; total: number }> {
    const query = options.query?.trim().toLowerCase() ?? "";
    const where = `WHERE (? = 0 OR favorite = 1) AND instr(iris_lower(prompt || ' ' || model || ' ' ||
      coalesce(providerName, '') || ' ' || ratio), ?) > 0`;
    const filter = [Number(Boolean(options.favorite)), query] as const;
    const total = this.db.get<{ total: number }>(`SELECT count(*) AS total FROM images ${where}`, ...filter)?.total ?? 0;
    const direction = options.sort === "oldest" ? "ASC" : "DESC";
    const items = this.db.all<ImageRow>(`SELECT * FROM images ${where} ORDER BY createdAt ${direction}, rowid ${direction}
      LIMIT ? OFFSET ?`, ...filter, options.limit, options.offset).map((row) => this.publicRow(row));
    return { items, total };
  }

  private publicRow(row: ImageRow): ImageRecord {
    const references = this.db.all<StoredReference>(`SELECT r.* FROM image_reference_links l
      JOIN image_references r ON r.id = l.referenceId WHERE l.imageId = ? ORDER BY l.position`, row.id).map(toPublicReference);
    return toPublicImage({ ...row, references, favorite: Boolean(row.favorite),
      providerId: row.providerId ?? undefined, providerName: row.providerName ?? undefined,
      revisedPrompt: row.revisedPrompt ?? undefined });
  }

  getImage(id: string): ImageRecord | undefined {
    const row = this.db.get<ImageRow>("SELECT * FROM images WHERE id = ?", id);
    return row && this.publicRow(row);
  }

  async setFavorite(id: string, favorite: boolean): Promise<ImageRecord> {
    this.db.run("UPDATE images SET favorite = ? WHERE id = ?", Number(favorite), id);
    const image = this.getImage(id);
    if (!image) throw new AppError(404, "IMAGE_NOT_FOUND", "作品不存在或已被删除。");
    return image;
  }

  async deleteImages(ids: string[]): Promise<string[]> {
    const uniqueIds = [...new Set(ids)];
    const parameters = uniqueIds.map(() => "?").join(",");
    const found = this.db.transaction(() => this.db.all<StoredImage>(
      `DELETE FROM images WHERE id IN (${parameters}) RETURNING id, filename, thumbnailFilename`, ...uniqueIds,
    ));
    if (found.length === 0) throw new AppError(404, "IMAGE_NOT_FOUND", "作品不存在或已被删除。");

    await Promise.all(
      found.flatMap((image) => {
        const removals = [
          fs.unlink(path.join(this.imagesDir, image.filename)).catch(() => undefined),
        ];
        if (image.thumbnailFilename) {
          removals.push(
            fs
              .unlink(path.join(this.thumbnailsDir, image.thumbnailFilename))
              .catch(() => undefined),
          );
        }
        return removals;
      }),
    );
    return found.map((image) => image.id);
  }
}
