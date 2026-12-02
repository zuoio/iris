import { getRatio, getResolution } from "../../shared/constants";
import type { AppConfig, ImageRecord } from "../../shared/types";

export function formatRelativeTime(iso: string): string {
  const timestamp = Date.parse(iso);
  if (!Number.isFinite(timestamp)) return "";
  const diff = Date.now() - timestamp;
  if (diff < 45_000) return "刚刚";
  if (diff < 60 * 60_000) return `${Math.max(1, Math.floor(diff / 60_000))} 分钟前`;
  if (diff < 24 * 60 * 60_000) return `${Math.floor(diff / 3_600_000)} 小时前`;
  if (diff < 7 * 24 * 60 * 60_000) return `${Math.floor(diff / 86_400_000)} 天前`;
  return new Date(timestamp).toLocaleDateString("zh-CN", {
    month: "short",
    day: "numeric",
  });
}

export function formatFullDate(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  return date.toLocaleString("zh-CN", {
    year: "numeric",
    month: "long",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return "0 B";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function formatDimensions(width: number, height: number): string {
  return `${width} × ${height}`;
}

export function describeSize(ratio: string, resolution: string): string {
  return `${ratio} · ${resolution.toUpperCase()}`;
}

export function getModelLabel(
  config: AppConfig | null,
  providerId: string | undefined,
  modelId: string,
): string {
  const exact = config?.models.find(
    (model) => model.providerId === providerId && model.id === modelId,
  );
  return exact?.label ?? config?.models.find((model) => model.id === modelId)?.label ?? modelId;
}

export function getProviderName(
  config: AppConfig | null,
  providerId: string | undefined,
  fallback?: string,
): string {
  if (fallback) return fallback;
  if (!providerId) return "未知供应商";
  return (
    config?.models.find((model) => model.providerId === providerId)?.providerName ??
    "未知供应商"
  );
}

export function getQualityLabel(quality: string): string {
  switch (quality) {
    case "auto":
      return "自动";
    case "low":
      return "快速";
    case "medium":
      return "标准";
    case "high":
      return "精细";
    default:
      return quality;
  }
}

export function getSizeDescription(image: Pick<ImageRecord, "ratio" | "resolution">): string {
  return `${getRatio(image.ratio).label} · ${getResolution(image.resolution).label}`;
}

export function extensionForMime(mimeType: string): string {
  switch (mimeType) {
    case "image/jpeg":
      return "jpg";
    case "image/webp":
      return "webp";
    case "image/gif":
      return "gif";
    case "image/avif":
      return "avif";
    default:
      return "png";
  }
}

export function downloadName(image: ImageRecord): string {
  return `iris-${image.id.slice(0, 8)}.${extensionForMime(image.mimeType)}`;
}

export async function copyText(text: string): Promise<void> {
  if (navigator.clipboard?.writeText) {
    await navigator.clipboard.writeText(text);
    return;
  }
  const element = document.createElement("textarea");
  element.value = text;
  element.setAttribute("readonly", "");
  element.style.position = "fixed";
  element.style.opacity = "0";
  document.body.appendChild(element);
  element.select();
  document.execCommand("copy");
  element.remove();
}

export function errorMessage(error: unknown): string {
  if (error instanceof Error && error.message) return error.message;
  return "出现未知错误，请重试。";
}

export function isAbortError(error: unknown): boolean {
  return error instanceof DOMException && error.name === "AbortError";
}
