import type {
  ApiErrorPayload,
  AppConfig,
  GenerateRequest,
  GenerateResponse,
  ImageListResponse,
  ImageRecord,
  ProviderInput,
  ProviderProbeInput,
  ProviderProbeResult,
  ProviderSummary,
  ProvidersResponse,
  UploadReferencesResponse,
} from "../shared/types";

export class ClientApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly detail?: string;

  constructor(status: number, code: string, message: string, detail?: string) {
    super(message);
    this.name = "ClientApiError";
    this.status = status;
    this.code = code;
    this.detail = detail;
  }
}

async function requestJson<T>(path: string, init?: RequestInit): Promise<T> {
  let response: Response;
  try {
    response = await fetch(path, init);
  } catch (error) {
    if (error instanceof DOMException && error.name === "AbortError") throw error;
    throw new ClientApiError(
      0,
      "NETWORK_ERROR",
      "无法连接本地服务，请确认后端已经启动。",
    );
  }

  if (!response.ok) {
    let payload: ApiErrorPayload | null = null;
    try {
      payload = (await response.json()) as ApiErrorPayload;
    } catch {
      // The server may return a non-JSON failure from a proxy.
    }
    throw new ClientApiError(
      response.status,
      payload?.error?.code ?? "REQUEST_FAILED",
      payload?.error?.message ?? `请求失败（${response.status}）。`,
      payload?.error?.detail,
    );
  }

  if (response.status === 204) return undefined as T;
  return (await response.json()) as T;
}

export function fetchConfig(): Promise<AppConfig> {
  return requestJson<AppConfig>("/api/config", { cache: "no-store" });
}

export function fetchProviders(): Promise<ProvidersResponse> {
  return requestJson<ProvidersResponse>("/api/providers", { cache: "no-store" });
}

export function probeProvider(
  input: ProviderProbeInput,
  signal?: AbortSignal,
): Promise<ProviderProbeResult> {
  return requestJson<ProviderProbeResult>("/api/providers/probe", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
    signal,
  });
}

export function createProvider(input: ProviderInput): Promise<{ provider: ProviderSummary }> {
  return requestJson<{ provider: ProviderSummary }>("/api/providers", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });
}

export function updateProvider(
  id: string,
  input: ProviderInput,
): Promise<{ provider: ProviderSummary }> {
  return requestJson<{ provider: ProviderSummary }>(
    `/api/providers/${encodeURIComponent(id)}`,
    {
      method: "PATCH",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(input),
    },
  );
}

export function deleteProvider(id: string): Promise<{ deletedId: string }> {
  return requestJson<{ deletedId: string }>(`/api/providers/${encodeURIComponent(id)}`, {
    method: "DELETE",
  });
}

export function uploadReferences(files: File[]): Promise<UploadReferencesResponse> {
  const form = new FormData();
  for (const file of files) form.append("files", file);
  return requestJson<UploadReferencesResponse>("/api/references", {
    method: "POST",
    body: form,
  });
}

export function generateImage(
  payload: GenerateRequest,
  signal?: AbortSignal,
): Promise<GenerateResponse> {
  return requestJson<GenerateResponse>("/api/generate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
    signal,
  });
}

export function fetchImages(params: {
  offset?: number;
  limit?: number;
  query?: string;
  favorite?: boolean;
  sort?: "newest" | "oldest";
  signal?: AbortSignal;
}): Promise<ImageListResponse> {
  const search = new URLSearchParams();
  search.set("offset", String(params.offset ?? 0));
  search.set("limit", String(params.limit ?? 30));
  if (params.query?.trim()) search.set("q", params.query.trim());
  if (params.favorite) search.set("favorite", "true");
  if (params.sort) search.set("sort", params.sort);
  return requestJson<ImageListResponse>(`/api/images?${search.toString()}`, {
    signal: params.signal,
    cache: "no-store",
  });
}

export function setImageFavorite(id: string, favorite: boolean): Promise<{ image: ImageRecord }> {
  return requestJson<{ image: ImageRecord }>(`/api/images/${encodeURIComponent(id)}`, {
    method: "PATCH",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ favorite }),
  });
}

export function deleteImages(ids: string[]): Promise<{ deletedIds: string[] }> {
  return requestJson<{ deletedIds: string[] }>("/api/images/bulk-delete", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ids }),
  });
}
