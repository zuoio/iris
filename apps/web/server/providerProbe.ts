import type { ProviderProbeModel, ProviderProbeResult } from "../shared/types";
import { serverConfig } from "./config";
import { AppError, redactApiKey } from "./errors";

const MODEL_LIST_LIMIT = 1000;
const PROBE_TIMEOUT_MS = Math.min(serverConfig.apiTimeoutMs, 20_000);

const IMAGE_MODEL_HINTS = [
  /gpt-image/i,
  /dall-?e/i,
  /imagen/i,
  /(?:^|[-_/])image(?:[-_/]|$)/i,
  /flux/i,
  /stable[-_ ]?diffusion/i,
  /sdxl/i,
  /sd3/i,
  /midjourney/i,
  /(?:^|[-_/])mj(?:[-_/]|$)/i,
  /ideogram/i,
  /recraft/i,
  /seedream/i,
  /seededit/i,
  /kolors/i,
  /qwen[-_]?image/i,
  /wanx/i,
  /nano[-_]?banana/i,
  /grok[-_]?image/i,
  /gpt4o[-_]?image/i,
  /doubao[-_]?image/i,
];

interface ProbeOptions {
  baseUrl: string;
  apiKey: string;
}

interface RawModel {
  id: string;
  ownedBy?: string;
  endpointTypes: Set<string>;
}

function cleanDetail(value: unknown, key: string): string | undefined {
  if (typeof value !== "string" || !value.trim()) return undefined;
  return redactApiKey(value, key).replace(/\s+/g, " ").trim().slice(0, 700);
}

function readErrorPayload(text: string, key: string): string | undefined {
  try {
    const parsed = JSON.parse(text) as {
      error?: { message?: string };
      message?: string;
    };
    return cleanDetail(parsed.error?.message ?? parsed.message, key);
  } catch {
    return cleanDetail(text, key);
  }
}

function authorizationHeader(apiKey: string): string | undefined {
  if (!apiKey) return undefined;
  return apiKey.toLowerCase().startsWith("bearer ") ? apiKey : `Bearer ${apiKey}`;
}

function endpointTypesFrom(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value
    .filter((entry): entry is string => typeof entry === "string")
    .map((entry) => entry.trim().toLowerCase())
    .filter(Boolean);
}

function looksLikeImageModel(id: string): boolean {
  return IMAGE_MODEL_HINTS.some((pattern) => pattern.test(id));
}

function extractRawModels(payload: unknown): RawModel[] | null {
  if (!payload || typeof payload !== "object") return null;
  const source = payload as Record<string, unknown>;
  const items = Array.isArray(payload)
    ? payload
    : Array.isArray(source.data)
      ? source.data
      : Array.isArray(source.models)
        ? source.models
        : null;
  if (!items) return null;

  const byId = new Map<string, RawModel>();
  for (const entry of items) {
    const item =
      typeof entry === "string"
        ? { id: entry }
        : entry && typeof entry === "object"
          ? (entry as Record<string, unknown>)
          : null;
    if (!item) continue;
    const id =
      typeof item.id === "string"
        ? item.id.trim()
        : typeof item.name === "string"
          ? item.name.trim()
          : "";
    if (!id) continue;

    const endpointTypes = endpointTypesFrom(item.supported_endpoint_types);
    const ownedBy =
      typeof item.owned_by === "string"
        ? item.owned_by.trim() || undefined
        : typeof item.ownedBy === "string"
          ? item.ownedBy.trim() || undefined
          : undefined;

    const existing = byId.get(id);
    if (existing) {
      if (!existing.ownedBy && ownedBy) existing.ownedBy = ownedBy;
      for (const type of endpointTypes) existing.endpointTypes.add(type);
      continue;
    }
    byId.set(id, {
      id,
      ownedBy,
      endpointTypes: new Set(endpointTypes),
    });
  }
  return [...byId.values()];
}

function mapHttpError(status: number, detail?: string): AppError {
  if (status === 401 || status === 403) {
    return new AppError(
      502,
      "PROBE_AUTH_FAILED",
      "连接失败：API Key 无效或没有模型访问权限。",
      detail,
    );
  }
  if (status === 404 || status === 405) {
    return new AppError(
      502,
      "PROBE_MODELS_UNAVAILABLE",
      "连接失败：未找到 /models 接口，请确认 Base URL 包含正确的 /v1。",
      detail,
    );
  }
  if (status === 429) {
    return new AppError(429, "PROBE_RATE_LIMITED", "请求过于频繁，请稍后再试。", detail);
  }
  if (status >= 500) {
    return new AppError(502, "PROBE_UPSTREAM_ERROR", "供应商服务异常，请稍后重试。", detail);
  }
  return new AppError(502, "PROBE_REJECTED", "供应商拒绝了模型列表请求。", detail);
}

export async function probeProviderModels(options: ProbeOptions): Promise<ProviderProbeResult> {
  const endpoint = `${options.baseUrl}/models`;
  const headers: Record<string, string> = {
    Accept: "application/json",
    "User-Agent": "Iris-Image-Studio/1.0",
  };
  const authorization = authorizationHeader(options.apiKey);
  if (authorization) headers.Authorization = authorization;

  const startedAt = Date.now();
  let response: Response;
  try {
    response = await fetch(endpoint, {
      method: "GET",
      headers,
      signal: AbortSignal.timeout(PROBE_TIMEOUT_MS),
    });
  } catch (error) {
    if (error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError")) {
      throw new AppError(504, "PROBE_TIMEOUT", "连接超时，请检查供应商地址或网络。");
    }
    throw new AppError(
      502,
      "PROBE_UNREACHABLE",
      "无法连接供应商，请检查 Base URL、网络或代理设置。",
      error instanceof Error ? cleanDetail(error.message, options.apiKey) : undefined,
    );
  }

  const responseText = await response.text();
  const latencyMs = Date.now() - startedAt;

  if (!response.ok) {
    throw mapHttpError(response.status, readErrorPayload(responseText, options.apiKey));
  }

  let payload: unknown;
  try {
    payload = JSON.parse(responseText);
  } catch {
    throw new AppError(
      502,
      "PROBE_INVALID_RESPONSE",
      "供应商返回的内容不是有效的 JSON 模型列表。",
      cleanDetail(responseText, options.apiKey),
    );
  }

  if (payload && typeof payload === "object" && !Array.isArray(payload)) {
    const record = payload as Record<string, unknown>;
    if (record.success === false) {
      throw new AppError(
        502,
        "PROBE_REJECTED",
        "供应商拒绝返回模型列表。",
        cleanDetail(record.message, options.apiKey),
      );
    }
  }

  const rawModels = extractRawModels(payload);
  if (!rawModels) {
    throw new AppError(
      502,
      "PROBE_INVALID_RESPONSE",
      "供应商返回的数据不是标准模型列表。",
    );
  }

  const models: ProviderProbeModel[] = rawModels.map((model) => ({
    id: model.id,
    ...(model.ownedBy ? { ownedBy: model.ownedBy } : {}),
    endpointTypes: [...model.endpointTypes],
    // Explicit metadata wins; fall back to the model ID only for entries that
    // arrive without endpoint types (common for custom new-api channels).
    imageCapable:
      model.endpointTypes.has("image-generation") ||
      (model.endpointTypes.size === 0 && looksLikeImageModel(model.id)),
  }));

  models.sort((a, b) => {
    if (a.imageCapable !== b.imageCapable) return a.imageCapable ? -1 : 1;
    return a.id.localeCompare(b.id, "en", { sensitivity: "base", numeric: true });
  });

  const truncated = models.length > MODEL_LIST_LIMIT;
  const limited = truncated ? models.slice(0, MODEL_LIST_LIMIT) : models;

  return {
    latencyMs,
    imageModelCount: limited.filter((model) => model.imageCapable).length,
    models: limited,
    truncated,
  };
}
