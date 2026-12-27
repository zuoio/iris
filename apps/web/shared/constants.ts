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
  longEdge: number;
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
    longEdge: 1024,
  },
  {
    id: "2k",
    label: "2K",
    hint: "高清细节",
    longEdge: 2048,
  },
  {
    id: "4k",
    label: "4K",
    hint: "超清输出",
    longEdge: 4096,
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
 * Scale by the long edge and round the proportional short edge to 16px.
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
  const scale = getResolution(resolutionId).longEdge / Math.max(ratio.width, ratio.height);
  const width = snapTo16(ratio.width * scale);
  const height = snapTo16(ratio.height * scale);
  return { width, height, size: `${width}x${height}` };
}
