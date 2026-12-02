import type { BatchSize } from "../types";

export const BATCH_SIZE_OPTIONS: readonly BatchSize[] = [1, 2, 3, 4];

/** Old localStorage records predate batch generation and must fall back to a single image. */
export function normalizeBatchSize(value: unknown): BatchSize {
  return BATCH_SIZE_OPTIONS.find((size) => size === value) ?? 1;
}
