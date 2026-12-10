import { randomUUID } from "node:crypto";
import path from "node:path";
import { DEFAULT_PROVIDER_RPM, MAX_PROVIDER_RPM, MAX_PROVIDER_TIMEOUT_SECONDS } from "../shared/types";
import { IrisDatabase, readLegacyArray } from "./database";
import { serverConfig } from "./config";
import { AppError } from "./errors";
import { DEFAULT_IMAGE_QUALITIES, humanizeModelId } from "./models";
import type {
  ApiFormat,
  ModelInfo,
  ProviderInput,
  ProviderModel,
  ProviderSummary,
} from "../shared/types";

interface StoredProvider {
  id: string;
  name: string;
  baseUrl: string;
  apiFormat: ApiFormat;
  enabled: boolean;
  rpm: number;
  timeoutSeconds: number | null;
  apiKey: string;
  models: ProviderModel[];
  createdAt: string;
  updatedAt: string;
}

export interface ProviderForGeneration {
  provider: ProviderSummary;
  apiKey: string;
  baseUrl: string;
}

const MAX_PROVIDERS = 20;
const MAX_MODELS = 30;
const MAX_NAME_LENGTH = 60;
const MAX_BASE_URL_LENGTH = 1000;
const MAX_API_KEY_LENGTH = 4096;
const MAX_MODEL_ID_LENGTH = 120;
const MAX_MODEL_LABEL_LENGTH = 80;

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

function cleanName(value: unknown): string {
  const name = typeof value === "string" ? value.replace(/\s+/g, " ").trim() : "";
  if (!name) throw new AppError(400, "PROVIDER_NAME_REQUIRED", "请填写供应商名称。");
  if (name.length > MAX_NAME_LENGTH) {
    throw new AppError(400, "PROVIDER_NAME_TOO_LONG", `供应商名称不能超过 ${MAX_NAME_LENGTH} 个字符。`);
  }
  return name;
}

export function normalizeProviderBaseUrl(value: unknown): string {
  const raw = typeof value === "string" ? value.trim() : "";
  if (!raw) throw new AppError(400, "BASE_URL_REQUIRED", "请填写 Base URL。");
  if (raw.length > MAX_BASE_URL_LENGTH) {
    throw new AppError(400, "BASE_URL_TOO_LONG", "Base URL 过长。");
  }

  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    throw new AppError(400, "INVALID_BASE_URL", "Base URL 不是有效的网址。");
  }

  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new AppError(400, "INVALID_BASE_URL", "Base URL 仅支持 http:// 或 https://。");
  }
  if (parsed.username || parsed.password) {
    throw new AppError(400, "INVALID_BASE_URL", "Base URL 不应包含账号或密码。");
  }
  if (parsed.search || parsed.hash) {
    throw new AppError(400, "INVALID_BASE_URL", "Base URL 不应包含查询参数或锚点。");
  }

  let pathname = parsed.pathname.replace(/\/+$/, "");
  pathname = pathname.replace(/\/(?:images\/generations|images\/edits|models)$/, "");
  parsed.pathname = pathname || "/";
  return parsed.toString().replace(/\/+$/, "");
}

function normalizeModels(value: unknown): ProviderModel[] {
  if (!Array.isArray(value)) {
    throw new AppError(400, "INVALID_MODELS", "模型列表格式不正确。");
  }

  const models: ProviderModel[] = [];
  const seen = new Set<string>();
  for (const entry of value) {
    const source = typeof entry === "string" ? { id: entry } : entry;
    if (!isRecord(source)) continue;
    const id = typeof source.id === "string" ? source.id.trim() : "";
    if (!id) continue;
    if (id.length > MAX_MODEL_ID_LENGTH || !/^[^\s\u0000-\u001f]+$/.test(id)) {
      throw new AppError(400, "INVALID_MODEL_ID", `模型 ID「${id.slice(0, 48)}」格式不正确。`);
    }
    if (seen.has(id)) continue;
    seen.add(id);
    const rawLabel = typeof source.label === "string" ? source.label.replace(/\s+/g, " ").trim() : "";
    const label = (rawLabel || humanizeModelId(id)).slice(0, MAX_MODEL_LABEL_LENGTH);
    models.push({ id, label });
    if (models.length >= MAX_MODELS) break;
  }

  if (models.length === 0) {
    throw new AppError(400, "MODELS_REQUIRED", "请至少添加一个图像模型。");
  }
  return models;
}

function normalizeApiFormat(value: unknown): ApiFormat {
  if (value === undefined || value === "") return "openai-images";
  if (value !== "openai-images") {
    throw new AppError(400, "UNSUPPORTED_API_FORMAT", "当前仅支持 OpenAI Images 兼容接口。");
  }
  return value;
}

function normalizeApiKey(value: unknown): string | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== "string") {
    throw new AppError(400, "INVALID_API_KEY", "API Key 格式不正确。");
  }
  const key = value.trim();
  if (key.length > MAX_API_KEY_LENGTH) {
    throw new AppError(400, "API_KEY_TOO_LONG", "API Key 过长。");
  }
  return key;
}

function keyHint(apiKey: string): string | undefined {
  return apiKey.length >= 8 ? `••••${apiKey.slice(-4)}` : undefined;
}

function toSummary(provider: StoredProvider): ProviderSummary {
  return {
    id: provider.id,
    name: provider.name,
    baseUrl: provider.baseUrl,
    apiFormat: provider.apiFormat,
    enabled: provider.enabled,
    rpm: provider.rpm,
    timeoutSeconds: provider.timeoutSeconds,
    hasApiKey: Boolean(provider.apiKey),
    keyHint: keyHint(provider.apiKey),
    models: provider.models.map((model) => ({ ...model })),
    createdAt: provider.createdAt,
    updatedAt: provider.updatedAt,
  };
}

function normalizeRpm(value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value) || value < 1 || value > MAX_PROVIDER_RPM) {
    throw new AppError(400, "INVALID_RPM", `每分钟请求数须为 1–${MAX_PROVIDER_RPM} 的整数。`);
  }
  return value;
}

function normalizeTimeoutSeconds(value: unknown): number | null {
  if (value === null) return null;
  if (typeof value !== "number" || !Number.isInteger(value) || value < 1 || value > MAX_PROVIDER_TIMEOUT_SECONDS) {
    throw new AppError(400, "INVALID_PROVIDER_TIMEOUT", `超时时间须为 1–${MAX_PROVIDER_TIMEOUT_SECONDS} 秒的整数，或留空使用全局设置。`);
  }
  return value;
}

function parseStoredProviders(parsed: unknown[]): StoredProvider[] {
  const providers: StoredProvider[] = [];
  for (const value of parsed) {
    if (!isRecord(value)) continue;
    if (
      typeof value.id !== "string" ||
      typeof value.name !== "string" ||
      typeof value.baseUrl !== "string" ||
      typeof value.createdAt !== "string" ||
      typeof value.updatedAt !== "string"
    ) {
      continue;
    }
    const models = Array.isArray(value.models)
      ? value.models
          .filter(isRecord)
          .map((model) => ({
            id: typeof model.id === "string" ? model.id : "",
            label: typeof model.label === "string" ? model.label : undefined,
          }))
          .filter((model) => model.id)
      : [];
    providers.push({
      id: value.id,
      name: value.name,
      baseUrl: value.baseUrl,
      apiFormat: "openai-images",
      enabled: value.enabled !== false,
      rpm: value.rpm === undefined ? DEFAULT_PROVIDER_RPM : normalizeRpm(value.rpm),
      timeoutSeconds: value.timeoutSeconds === undefined ? null : normalizeTimeoutSeconds(value.timeoutSeconds),
      apiKey: typeof value.apiKey === "string" ? value.apiKey : "",
      models,
      createdAt: value.createdAt,
      updatedAt: value.updatedAt,
    });
  }
  return providers;
}

export class ProviderStore {
  constructor(private readonly dataDir: string, private readonly db: IrisDatabase) {}

  private get providers(): StoredProvider[] {
    return this.db.all<Omit<StoredProvider, "models" | "enabled"> & { enabled: number }>(
      "SELECT * FROM providers ORDER BY rowid",
    ).map((provider) => ({
      ...provider,
      enabled: Boolean(provider.enabled),
      models: this.db.all<ProviderModel>(
        "SELECT id, label FROM provider_models WHERE providerId = ? ORDER BY position", provider.id,
      ),
    }));
  }

  private writeProvider(provider: StoredProvider): void {
    this.db.run(`INSERT INTO providers (id, name, baseUrl, apiFormat, enabled, apiKey, rpm, timeoutSeconds, createdAt, updatedAt)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,
      baseUrl=excluded.baseUrl, apiFormat=excluded.apiFormat, enabled=excluded.enabled,
      apiKey=excluded.apiKey, rpm=excluded.rpm, timeoutSeconds=excluded.timeoutSeconds, updatedAt=excluded.updatedAt`,
    provider.id, provider.name, provider.baseUrl, provider.apiFormat, Number(provider.enabled),
    provider.apiKey, provider.rpm, provider.timeoutSeconds, provider.createdAt, provider.updatedAt);
    this.db.run("DELETE FROM provider_models WHERE providerId = ?", provider.id);
    provider.models.forEach((model, position) => this.db.run(
      "INSERT INTO provider_models VALUES (?, ?, ?, ?)", provider.id, model.id, model.label ?? null, position,
    ));
  }

  async init(): Promise<void> {
    await this.db.importLegacy("providers.json", () => readLegacyArray(path.join(this.dataDir, "providers.json")), (legacy) => {
      if (legacy) {
        for (const provider of parseStoredProviders(legacy)) this.writeProvider(provider);
      } else if (serverConfig.seed.apiKey) {
        const now = new Date().toISOString();
        this.writeProvider({
          id: randomUUID(), name: serverConfig.seed.name, baseUrl: serverConfig.seed.baseUrl,
          apiFormat: "openai-images", enabled: true, rpm: DEFAULT_PROVIDER_RPM, timeoutSeconds: null,
          apiKey: serverConfig.seed.apiKey,
          models: serverConfig.seed.models.map((model) => ({ ...model })), createdAt: now, updatedAt: now,
        });
        console.info("[providers] seeded initial provider from .env");
      }
    });
  }

  listPublic(): ProviderSummary[] {
    return this.providers.map(toSummary);
  }

  listAvailableModels(): ModelInfo[] {
    return this.providers
      .filter((provider) => provider.enabled)
      .flatMap((provider) =>
        provider.models.map((model) => ({
          id: model.id,
          label: model.label?.trim() || humanizeModelId(model.id),
          providerId: provider.id,
          providerName: provider.name,
          description: provider.name,
          qualities: [...DEFAULT_IMAGE_QUALITIES],
        })),
      );
  }

  enabledProviderCount(): number {
    return this.providers.filter((provider) => provider.enabled && provider.models.length > 0).length;
  }

  getDefaultSelection(preferredModelId?: string): { providerId: string; model: string } {
    const available = this.listAvailableModels();
    if (available.length === 0) return { providerId: "", model: "" };
    const preferred =
      available.find((model) => model.id === preferredModelId) ??
      available.find((model) => model.id === serverConfig.seed.defaultModel) ??
      available[0];
    return { providerId: preferred.providerId, model: preferred.id };
  }

  async create(input: ProviderInput): Promise<ProviderSummary> {
    if (this.providers.length >= MAX_PROVIDERS) {
      throw new AppError(400, "TOO_MANY_PROVIDERS", `最多添加 ${MAX_PROVIDERS} 个供应商。`);
    }
    const normalized = this.normalizeInput(input);
    this.ensureUniqueName(normalized.name);
    const now = new Date().toISOString();
    const provider: StoredProvider = {
      id: randomUUID(),
      ...normalized,
      apiKey: normalized.apiKey ?? "",
      createdAt: now,
      updatedAt: now,
    };
    this.db.transaction(() => this.writeProvider(provider));
    return toSummary(provider);
  }

  async update(id: string, input: ProviderInput): Promise<ProviderSummary> {
    const provider = this.providers.find((item) => item.id === id);
    if (!provider) throw new AppError(404, "PROVIDER_NOT_FOUND", "供应商不存在。");
    const normalized = this.normalizeInput(input, provider);
    this.ensureUniqueName(normalized.name, id);
    const updated = {
      ...provider,
      ...normalized,
      apiKey: normalized.apiKey ?? provider.apiKey,
      updatedAt: new Date().toISOString(),
    };
    this.db.transaction(() => this.writeProvider(updated));
    return toSummary(updated);
  }

  async delete(id: string): Promise<void> {
    if (!this.db.run("DELETE FROM providers WHERE id = ?", id).changes) {
      throw new AppError(404, "PROVIDER_NOT_FOUND", "供应商不存在。");
    }
  }

  getStoredApiKey(providerId: string): string {
    const provider = this.providers.find((item) => item.id === providerId);
    if (!provider) {
      throw new AppError(404, "PROVIDER_NOT_FOUND", "供应商不存在。");
    }
    return provider.apiKey;
  }

  findForGeneration(providerId: string, modelId: string): ProviderForGeneration {
    const provider = this.providers.find((item) => item.id === providerId);
    if (!provider) {
      throw new AppError(400, "PROVIDER_NOT_FOUND", "所选模型供应商不存在，请重新选择。");
    }
    if (!provider.enabled) {
      throw new AppError(400, "PROVIDER_DISABLED", "该模型供应商已停用，请重新选择。");
    }
    const model = provider.models.find((item) => item.id === modelId);
    if (!model) {
      throw new AppError(400, "MODEL_NOT_FOUND", "所选模型不属于当前供应商，请重新选择。");
    }
    return {
      provider: toSummary(provider),
      apiKey: provider.apiKey,
      baseUrl: provider.baseUrl,
    };
  }

  private ensureUniqueName(name: string, exceptId?: string): void {
    const duplicate = this.providers.some(
      (provider) =>
        provider.id !== exceptId && provider.name.toLowerCase() === name.toLowerCase(),
    );
    if (duplicate) {
      throw new AppError(409, "PROVIDER_NAME_EXISTS", "已有同名供应商，请换一个名称。");
    }
  }

  private normalizeInput(
    input: ProviderInput,
    existing?: StoredProvider,
  ): Omit<StoredProvider, "id" | "createdAt" | "updatedAt" | "apiKey"> & { apiKey?: string } {
    if (!isRecord(input)) {
      throw new AppError(400, "INVALID_PROVIDER", "供应商配置格式不正确。");
    }
    const name = cleanName(input.name);
    const baseUrl = normalizeProviderBaseUrl(input.baseUrl);
    const models = normalizeModels(input.models);
    const apiFormat = normalizeApiFormat(input.apiFormat);
    const enabled = input.enabled === undefined ? (existing?.enabled ?? true) : Boolean(input.enabled);
    const suppliedKey = normalizeApiKey(input.apiKey);

    let apiKey: string | undefined;
    if (input.clearApiKey === true) {
      apiKey = "";
    } else if (suppliedKey !== undefined && suppliedKey !== "") {
      apiKey = suppliedKey;
    } else if (!existing) {
      apiKey = "";
    }

    const rpm = input.rpm === undefined ? (existing?.rpm ?? DEFAULT_PROVIDER_RPM) : normalizeRpm(input.rpm);
    const timeoutSeconds = input.timeoutSeconds === undefined
      ? (existing?.timeoutSeconds ?? null)
      : normalizeTimeoutSeconds(input.timeoutSeconds);
    return { name, baseUrl, apiFormat, enabled, models, apiKey, rpm, timeoutSeconds };
  }
}
