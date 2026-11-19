import type { QualityId } from "../shared/constants";
import type { ProviderModel } from "../shared/types";

export const DEFAULT_IMAGE_QUALITIES: QualityId[] = ["auto", "low", "medium", "high"];

const DEFAULT_SEED_MODEL_IDS = [
  "gpt-image-2",
  "gpt-image-2.5-flare",
  "gpt-image-2.5-sunburst",
];

export function humanizeModelId(id: string): string {
  return id
    .split(/[-_]/g)
    .filter(Boolean)
    .map((part) => {
      if (/^\d+(\.\d+)?$/.test(part)) return part;
      if (part.toLowerCase() === "gpt") return "GPT";
      return part.charAt(0).toUpperCase() + part.slice(1);
    })
    .join(" ");
}

export function resolveSeedModels(): ProviderModel[] {
  const raw = process.env.IMAGE_MODELS?.trim();
  const ids = raw
    ? raw
        .split(",")
        .map((id) => id.trim())
        .filter(Boolean)
    : DEFAULT_SEED_MODEL_IDS;

  return [...new Set(ids)].slice(0, 30).map((id) => ({
    id,
    label: humanizeModelId(id),
  }));
}
