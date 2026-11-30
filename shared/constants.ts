export type RatioId = "auto" | "1:1" | "4:3" | "3:2" | "16:9" | "9:16" | "2:3" | "3:4";
export type ResolutionId = "1k" | "2k" | "4k";
export type QualityId = "auto" | "low" | "medium" | "high";

export interface RatioOption {
  id: RatioId;
  label: string;
  width: number;
  height: number;
  hint: string;
  /** Dimensions are chosen by the model; width/height are UI fallbacks only. */
  automatic?: boolean;
}

export interface ResolutionOption {
  id: ResolutionId;
  label: string;
  hint: string;
  maxLongEdge: number;
  maxShortEdge: number;
}

export interface QualityOption {
  id: QualityId;
  label: string;
  hint: string;
}

export const RATIO_OPTIONS: RatioOption[] = [
  { id: "auto", label: "自动", width: 1, height: 1, hint: "由模型决定", automatic: true },
  { id: "1:1", label: "1:1", width: 1, height: 1, hint: "方形" },
  { id: "4:3", label: "4:3", width: 4, height: 3, hint: "横向" },
  { id: "3:2", label: "3:2", width: 3, height: 2, hint: "横向" },
  { id: "16:9", label: "16:9", width: 16, height: 9, hint: "宽幅" },
  { id: "9:16", label: "9:16", width: 9, height: 16, hint: "竖屏" },
  { id: "2:3", label: "2:3", width: 2, height: 3, hint: "竖向" },
  { id: "3:4", label: "3:4", width: 3, height: 4, hint: "竖向" },
];

export const RESOLUTION_OPTIONS: ResolutionOption[] = [
  {
    id: "1k",
    label: "1K",
    hint: "快速探索",
    maxLongEdge: 1024,
    maxShortEdge: 1024,
  },
  {
    id: "2k",
    label: "2K",
    hint: "高清细节",
    maxLongEdge: 2048,
    maxShortEdge: 2048,
  },
  {
    id: "4k",
    label: "4K",
    hint: "超清输出",
    maxLongEdge: 3840,
    maxShortEdge: 2160,
  },
];

export const QUALITY_OPTIONS: QualityOption[] = [
  { id: "auto", label: "自动", hint: "由模型判断" },
  { id: "low", label: "快速", hint: "速度优先" },
  { id: "medium", label: "标准", hint: "平衡质量" },
  { id: "high", label: "精细", hint: "细节优先" },
];

export const DEFAULT_QUALITY: QualityId = "auto";
export const DEFAULT_RATIO: RatioId = "1:1";
export const DEFAULT_RESOLUTION: ResolutionId = "1k";

export function getRatio(id: RatioId): RatioOption {
  return (
    RATIO_OPTIONS.find((item) => item.id === id) ??
    RATIO_OPTIONS.find((item) => item.id === DEFAULT_RATIO) ??
    RATIO_OPTIONS[0]
  );
}

export function getResolution(id: ResolutionId): ResolutionOption {
  return RESOLUTION_OPTIONS.find((item) => item.id === id) ?? RESOLUTION_OPTIONS[0];
}

export function snapTo16(value: number): number {
  return Math.max(256, Math.round(value / 16) * 16);
}

/**
 * Resolve a ratio + resolution into a concrete WIDTHxHEIGHT request.
 * The long edge follows the resolution tier; 4K is bounded to a 3840×2160
 * envelope so arbitrary gpt-image-2 sizes stay within the supported range.
 * Both dimensions are then snapped to multiples of 16, as the API requires.
 */
export function computeSize(ratioId: RatioId, resolutionId: ResolutionId): {
  width: number;
  height: number;
  size: string;
} {
  if (ratioId === "auto") {
    // `size=auto` lets the model pick dimensions. The returned numbers are only
    // a 1:1 placeholder for generation previews and never sent as the size.
    return { width: 1024, height: 1024, size: "auto" };
  }

  const ratio = getRatio(ratioId);
  const resolution = getResolution(resolutionId);
  const aspect = ratio.width / ratio.height;

  let width: number;
  let height: number;

  if (aspect >= 1) {
    width = resolution.maxLongEdge;
    height = width / aspect;
    if (height > resolution.maxShortEdge) {
      height = resolution.maxShortEdge;
      width = height * aspect;
    }
  } else {
    height = resolution.maxLongEdge;
    width = height * aspect;
    if (width > resolution.maxShortEdge) {
      width = resolution.maxShortEdge;
      height = width / aspect;
    }
  }

  const finalWidth = snapTo16(width);
  const finalHeight = snapTo16(height);
  return {
    width: finalWidth,
    height: finalHeight,
    size: `${finalWidth}x${finalHeight}`,
  };
}
