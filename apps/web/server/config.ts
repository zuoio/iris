import path from "node:path";
import dotenv from "dotenv";
import {
  DEFAULT_QUALITY,
  DEFAULT_RATIO,
  DEFAULT_RESOLUTION,
  QUALITY_OPTIONS,
  RATIO_OPTIONS,
  RESOLUTION_OPTIONS,
  type QualityId,
  type RatioId,
  type ResolutionId,
} from "../shared/constants";
import { MAX_PROVIDER_TIMEOUT_SECONDS } from "../shared/types";
import { resolveSeedModels } from "./models";

dotenv.config({ quiet: true });

function asPositiveInt(value: string | undefined, fallback: number, max = Number.MAX_SAFE_INTEGER): number {
  const parsed = Number.parseInt(value ?? "", 10);
  if (!Number.isFinite(parsed) || parsed <= 0) return fallback;
  return Math.min(parsed, max);
}

function asRatio(value: string | undefined): RatioId {
  const candidate = value?.trim() as RatioId | undefined;
  return RATIO_OPTIONS.some((option) => option.id === candidate) ? candidate! : DEFAULT_RATIO;
}

function asResolution(value: string | undefined): ResolutionId {
  const candidate = value?.trim().toLowerCase() as ResolutionId | undefined;
  return RESOLUTION_OPTIONS.some((option) => option.id === candidate) ? candidate! : DEFAULT_RESOLUTION;
}

function asQuality(value: string | undefined): QualityId {
  const candidate = value?.trim().toLowerCase() as QualityId | undefined;
  return QUALITY_OPTIONS.some((option) => option.id === candidate) ? candidate! : DEFAULT_QUALITY;
}

function asHost(value: string | undefined): string {
  const candidate = value?.trim();
  return candidate && /^[a-zA-Z0-9.:-]+$/.test(candidate) ? candidate : "127.0.0.1";
}

function providerNameFromEnv(baseUrl: string): string {
  const configured = process.env.OPENAI_PROVIDER_NAME?.trim();
  if (configured) return configured.slice(0, 60);
  try {
    const host = new URL(baseUrl).hostname.toLowerCase();
    return host.endsWith("openai.com") ? "OpenAI" : "默认图像服务";
  } catch {
    return "默认图像服务";
  }
}

const seedModels = resolveSeedModels();
const requestedDefaultModel = process.env.DEFAULT_IMAGE_MODEL?.trim();
const defaultModel =
  seedModels.find((model) => model.id === requestedDefaultModel)?.id ??
  seedModels[0]?.id ??
  "";
const baseUrl = (process.env.OPENAI_BASE_URL?.trim() || "https://api.openai.com/v1").replace(/\/+$/, "");
const rawDataDir = process.env.DATA_DIR?.trim() || "data";
const editField = process.env.OPENAI_IMAGE_EDIT_FIELD?.trim() || "image[]";
const port = asPositiveInt(process.env.PORT, 8790, 65535);
const host = asHost(process.env.HOST);
const apiTimeoutMs = asPositiveInt(process.env.API_TIMEOUT_MS, 300_000, MAX_PROVIDER_TIMEOUT_SECONDS * 1000);
const rawApiKey = process.env.OPENAI_API_KEY?.trim() || "";
const apiKey = rawApiKey === "sk-your-key-here" ? "" : rawApiKey;

export const serverConfig = {
  port,
  host,
  apiTimeoutMs,
  dataDir: path.isAbsolute(rawDataDir) ? rawDataDir : path.resolve(process.cwd(), rawDataDir),
  maxReferences: 4,
  maxUploadMb: 20,
  maxPromptChars: 32_000,
  editField: /^[a-zA-Z0-9[\]_-]+$/.test(editField) ? editField : "image[]",
  seed: {
    apiKey,
    baseUrl,
    name: providerNameFromEnv(baseUrl),
    models: seedModels,
    defaultModel,
  },
  defaults: {
    ratio: asRatio(process.env.DEFAULT_IMAGE_RATIO),
    resolution: asResolution(process.env.DEFAULT_IMAGE_RESOLUTION),
    quality: asQuality(process.env.DEFAULT_IMAGE_QUALITY),
  },
} as const;
