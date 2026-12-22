import type {
  ApiErrorPayload,
  AppConfig,
  ChatSession,
  StudioSnapshot,
  SubmitGeneration,
  GenerateResponse,
  ImageListResponse,
  ImageRecord,
  ProviderInput,
  ProviderProbeInput,
  ProviderProbeResult,
  ProviderSummary,
  ProvidersResponse,
  UploadReferencesResponse,
  CreativeSettings, GalleryDraftPlan, GalleryFilters, GallerySearch, GalleryMaterial, GalleryMaterialsResponse, ImageReference, MaterialCategory, MaterialDetailsInput, PoseImageKind, PrepareGalleryDraft,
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

export function submitGeneration(payload: SubmitGeneration): Promise<GenerateResponse> {
  return requestJson<GenerateResponse>("/api/generate", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
}

export function fetchStudio(revision: number, signal?: AbortSignal): Promise<StudioSnapshot | undefined> {
  return requestJson<StudioSnapshot | undefined>(`/api/studio?revision=${revision}`, { cache: "no-store", signal });
}

export function importSession(session: ChatSession, signal: AbortSignal): Promise<void> {
  // The server resolves existing image metadata from IDs instead of importing browser copies.
  const imageId = (image?: ImageRecord) => image && { id: image.id, providerName: image.providerName };
  return requestJson<void>("/api/studio/import", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ...session, messages: session.messages.map((message) => message.role === "user"
      ? { ...message, references: (message.references ?? []).map(({ id }) => ({ id })) }
      : { ...message, image: imageId(message.image), items: message.items?.map((item) => ({ ...item, image: imageId(item.image) })) }),
    }),
    signal,
  });
}

export function renameSession(id: string, title: string): Promise<void> {
  return requestJson<void>(`/api/sessions/${encodeURIComponent(id)}`, {
    method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ title }),
  });
}

export function deleteSession(id: string): Promise<void> {
  return requestJson<void>(`/api/sessions/${encodeURIComponent(id)}`, { method: "DELETE" });
}

export function retryGeneration(sessionId: string, messageId: string, itemId: string): Promise<{ accepted: true }> {
  const url = [sessionId, messageId, itemId].map(encodeURIComponent);
  return requestJson<{ accepted: true }>(`/api/sessions/${url[0]}/messages/${url[1]}/jobs/${url[2]}/retry`, { method: "POST" });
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

export function fetchGalleryMaterials(options: GallerySearch & {
  adult: boolean; pageSize: number;
  category: MaterialCategory; q: string; offset: number; localOnly: boolean;
  filters: GalleryFilters; poseImage: PoseImageKind;
}, signal?: AbortSignal): Promise<GalleryMaterialsResponse> {
  const { category, q, offset, localOnly, filters, poseImage } = options;
  const query = new URLSearchParams({ category, q, offset: String(offset), localOnly: String(localOnly), poseImage, adult: String(options.adult), pageSize: String(options.pageSize) });
  for (const [field, value] of Object.entries(filters)) if (value) query.set(field, value);
  return requestJson<GalleryMaterialsResponse>(`/api/gallery/search?${query}`, { signal, cache: "no-store",
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ favorites: options.favorites, restore: options.restore }) });
}

export function uploadGalleryMaterial(file: File, category: MaterialCategory, name: string, description: string) {
  const body = new FormData();
  body.set("file", file);
  body.set("category", category);
  body.set("name", name);
  body.set("description", description);
  return requestJson<GalleryMaterial>("/api/gallery/materials", { method: "POST", body });
}

export function updateGalleryMaterial(id: string, input: MaterialDetailsInput) {
  return requestJson<GalleryMaterial>(`/api/gallery/materials/${encodeURIComponent(id)}`, {
    method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify(input),
  });
}

export function deleteGalleryMaterial(id: string) {
  return requestJson<void>(`/api/gallery/materials/${encodeURIComponent(id)}`, { method: "DELETE" });
}

export function fetchCreativeSettings(signal?: AbortSignal) {
  return requestJson<CreativeSettings>("/api/creative-settings", { signal, cache: "no-store" });
}

export function saveCreativeSettings(input: CreativeSettings) {
  return requestJson<CreativeSettings>("/api/creative-settings", {
    method: "PUT", headers: { "Content-Type": "application/json" }, body: JSON.stringify(input),
  });
}

export function planGalleryDraft(input: PrepareGalleryDraft) {
  return requestJson<GalleryDraftPlan>("/api/gallery/plan", {
    method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(input),
  });
}

export function prepareGalleryReference(id: string, signal: AbortSignal) {
  return requestJson<ImageReference>(`/api/gallery/materials/${encodeURIComponent(id)}/reference`, { method: "POST", signal });
}
