import { randomUUID } from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import { imageSize } from "image-size";
import sharp from "sharp";
import type { QualityId, RatioId, ResolutionId } from "../shared/constants";
import type { ImageRecord, ImageReference } from "../shared/types";
import { AppError } from "./errors";

type StoredImage = Omit<ImageRecord, "url" | "thumbnailUrl"> & {
  thumbnailFilename?: string;
};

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

async function readJsonArray<T>(filePath: string): Promise<T[]> {
  try {
    const raw = await fs.readFile(filePath, "utf8");
    const parsed: unknown = JSON.parse(raw);
    return Array.isArray(parsed) ? (parsed as T[]) : [];
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    if (code === "ENOENT") return [];
    if (error instanceof SyntaxError) {
      const backup = `${filePath}.corrupt-${Date.now()}`;
      await fs.rename(filePath, backup).catch(() => undefined);
      console.warn(`[store] ${path.basename(filePath)} was invalid; moved to ${path.basename(backup)}`);
      return [];
    }
    throw error;
  }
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
  private images: StoredImage[] = [];
  private references: StoredReference[] = [];
  private imagesWrite: Promise<void> = Promise.resolve();
  private referencesWrite: Promise<void> = Promise.resolve();

  readonly imagesDir: string;
  readonly referencesDir: string;
  readonly thumbnailsDir: string;

  constructor(readonly dataDir: string) {
    this.imagesDir = path.join(dataDir, "images");
    this.referencesDir = path.join(dataDir, "references");
    this.thumbnailsDir = path.join(dataDir, "thumbnails");
  }

  private get imagesFile(): string {
    return path.join(this.dataDir, "images.json");
  }

  private get referencesFile(): string {
    return path.join(this.dataDir, "references.json");
  }

  async init(): Promise<void> {
    await fs.mkdir(this.imagesDir, { recursive: true });
    await fs.mkdir(this.referencesDir, { recursive: true });
    await fs.mkdir(this.thumbnailsDir, { recursive: true });
    this.images = await readJsonArray<StoredImage>(this.imagesFile);
    this.references = await readJsonArray<StoredReference>(this.referencesFile);
  }

  private persistImages(): Promise<void> {
    const snapshot = JSON.stringify(this.images, null, 2);
    this.imagesWrite = this.imagesWrite
      .catch(() => undefined)
      .then(() => writeAtomic(this.imagesFile, snapshot));
    return this.imagesWrite;
  }

  private persistReferences(): Promise<void> {
    const snapshot = JSON.stringify(this.references, null, 2);
    this.referencesWrite = this.referencesWrite
      .catch(() => undefined)
      .then(() => writeAtomic(this.referencesFile, snapshot));
    return this.referencesWrite;
  }

  async addReferences(files: ReferenceFile[]): Promise<ImageReference[]> {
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

      this.references.push(...newRecords);
      await this.persistReferences();
    } catch (error) {
      this.references = this.references.filter(
        (reference) => !newRecords.some((record) => record.id === reference.id),
      );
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
      const reference = this.references.find((entry) => entry.id === id);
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

  async saveGeneratedImage(input: SaveGeneratedInput): Promise<ImageRecord> {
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

    this.images.push(stored);
    try {
      await this.persistImages();
    } catch (error) {
      this.images = this.images.filter((image) => image.id !== id);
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
    const query = options.query?.trim().toLowerCase();
    let filtered = this.images.filter((image) => {
      if (options.favorite && !image.favorite) return false;
      if (query) {
        const haystack =
          `${image.prompt} ${image.model} ${image.providerName ?? ""} ${image.ratio}`.toLowerCase();
        if (!haystack.includes(query)) return false;
      }
      return true;
    });

    filtered = filtered.sort((a, b) => {
      const delta = Date.parse(a.createdAt) - Date.parse(b.createdAt);
      return options.sort === "oldest" ? delta : -delta;
    });

    const items = filtered.slice(options.offset, options.offset + options.limit).map(toPublicImage);
    return { items, total: filtered.length };
  }

  async getImage(id: string): Promise<ImageRecord | null> {
    const image = this.images.find((entry) => entry.id === id);
    return image ? toPublicImage(image) : null;
  }

  async setFavorite(id: string, favorite: boolean): Promise<ImageRecord> {
    const image = this.images.find((entry) => entry.id === id);
    if (!image) throw new AppError(404, "IMAGE_NOT_FOUND", "作品不存在或已被删除。");

    const previous = image.favorite;
    image.favorite = favorite;
    try {
      await this.persistImages();
    } catch (error) {
      image.favorite = previous;
      throw error;
    }
    return toPublicImage(image);
  }

  async deleteImages(ids: string[]): Promise<string[]> {
    const uniqueIds = [...new Set(ids)];
    const found = this.images.filter((image) => uniqueIds.includes(image.id));
    if (found.length === 0) {
      throw new AppError(404, "IMAGE_NOT_FOUND", "作品不存在或已被删除。");
    }

    const foundIds = new Set(found.map((image) => image.id));
    this.images = this.images.filter((image) => !foundIds.has(image.id));
    try {
      await this.persistImages();
    } catch (error) {
      this.images.push(...found);
      throw error;
    }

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
