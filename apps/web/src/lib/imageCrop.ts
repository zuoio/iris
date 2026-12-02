export interface CropRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface CropPoint {
  x: number;
  y: number;
}

const DEFAULT_OUTPUT_SIZE = 2048;

export function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

/**
 * Aspect ratios that differ by less than this are treated as equal. Generated
 * sizes are rounded to multiples of 16, so the same requested ratio can arrive
 * with a tiny pixel-level difference that should not force a crop.
 */
export function sameRatio(
  left: { width: number; height: number },
  right: { width: number; height: number },
): boolean {
  if (left.width <= 0 || left.height <= 0 || right.width <= 0 || right.height <= 0) return false;
  return Math.abs(left.width / left.height - right.width / right.height) < 0.002;
}

/** Largest centered rect with the target ratio that fits inside the source. */
export function getBaseCrop(width: number, height: number, ratio: number): CropRect {
  if (width / height > ratio) {
    return { x: ((width - height * ratio) / 2), y: 0, width: height * ratio, height };
  }
  return { x: 0, y: (height - width / ratio) / 2, width, height: width / ratio };
}

/**
 * The source rect the crop stage shows. `center` is where the user pushed the
 * crop window (0..1 of the source); at zoom 1 the base window already fills the
 * smallest dimension, so only the larger axis can move.
 */
export function getCropRect(
  width: number,
  height: number,
  ratio: number,
  zoom: number,
  center: CropPoint = { x: 0.5, y: 0.5 },
): CropRect {
  const base = getBaseCrop(width, height, ratio);
  const safeZoom = Number.isFinite(zoom) && zoom >= 1 ? zoom : 1;
  const cropWidth = base.width / safeZoom;
  const cropHeight = base.height / safeZoom;
  const x = clamp(center.x * width - cropWidth / 2, 0, width - cropWidth);
  const y = clamp(center.y * height - cropHeight / 2, 0, height - cropHeight);
  return { x, y, width: cropWidth, height: cropHeight };
}

/**
 * Constrains the crop center so the crop rect always stays inside the source.
 * Centers are expressed as 0..1 fractions of the source size.
 */
export function clampCropCenter(
  width: number,
  height: number,
  crop: CropRect,
  center: CropPoint,
): CropPoint {
  const halfX = crop.width / 2 / width;
  const halfY = crop.height / 2 / height;
  // Each pointer move re-clamps the previous center, so a center already at the
  // edge must stay put; the epsilon keeps float rounding from sliding it back.
  const epsilon = 1e-9;
  return {
    x: halfX >= 0.5 ? 0.5 : clamp(center.x, halfX - epsilon, 1 - halfX + epsilon),
    y: halfY >= 0.5 ? 0.5 : clamp(center.y, halfY - epsilon, 1 - halfY + epsilon),
  };
}

export function cropCenterOf(width: number, height: number, crop: CropRect): CropPoint {
  return {
    x: (crop.x + crop.width / 2) / width,
    y: (crop.y + crop.height / 2) / height,
  };
}

/** Pixel size of the exported crop; the long edge is capped to bound canvas memory. */
export function getCropOutputSize(
  crop: CropRect,
  ratio: number,
  maxLongEdge = DEFAULT_OUTPUT_SIZE,
): { width: number; height: number } {
  const longEdge = Math.max(crop.width, crop.height);
  const scale = longEdge > maxLongEdge ? maxLongEdge / longEdge : 1;
  const width = Math.max(1, Math.round(crop.width * scale));
  const height = Math.max(1, Math.max(1, Math.round(width / ratio)));
  return { width, height };
}

/**
 * Renders the visible crop into a new image. The result inherits the source
 * URL when the rect already covers the whole image, so callers never export a
 * re-encoded copy of an untouched image.
 */
export async function renderCrop(
  source: CanvasImageSource,
  crop: CropRect,
  ratio: number,
): Promise<{ blob: Blob; width: number; height: number }> {
  const { width, height } = getCropOutputSize(crop, ratio);
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("当前浏览器不支持图片裁剪。");
  context.imageSmoothingQuality = "high";
  context.drawImage(source, crop.x, crop.y, crop.width, crop.height, 0, 0, width, height);

  const webp = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/webp", 0.95));
  if (webp) return { blob: webp, width, height };
  const png = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/png"));
  if (!png) throw new Error("图片裁剪失败，请重试。");
  return { blob: png, width, height };
}
