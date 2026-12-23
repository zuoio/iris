import type { QualityId, RatioId, ResolutionId } from "./constants";

export type ApiFormat = "openai-images";

export interface ProviderModel {
  id: string;
  label?: string;
}

export interface ProviderSummary {
  id: string;
  name: string;
  baseUrl: string;
  apiFormat: ApiFormat;
  enabled: boolean;
  rpm: number;
  timeoutSeconds: number | null;
  hasApiKey: boolean;
  keyHint?: string;
  models: ProviderModel[];
  createdAt: string;
  updatedAt: string;
}

export interface ProviderInput {
  name: string;
  baseUrl: string;
  apiFormat?: ApiFormat;
  enabled?: boolean;
  rpm?: number;
  /** Omit to keep the current value; null inherits the server default. */
  timeoutSeconds?: number | null;
  apiKey?: string;
  clearApiKey?: boolean;
  models: ProviderModel[];
}

export interface ProvidersResponse {
  providers: ProviderSummary[];
}

export interface ProviderProbeInput {
  providerId?: string;
  baseUrl: string;
  apiKey?: string;
}

export interface ProviderProbeModel {
  id: string;
  ownedBy?: string;
  endpointTypes: string[];
  imageCapable: boolean;
}

export interface ProviderProbeResult {
  latencyMs: number;
  imageModelCount: number;
  models: ProviderProbeModel[];
  truncated: boolean;
}

export interface ModelInfo {
  id: string;
  label: string;
  providerId: string;
  providerName: string;
  description?: string;
  qualities: QualityId[];
}

export interface GenerationDefaults {
  providerId: string;
  model: string;
  ratio: RatioId;
  resolution: ResolutionId;
  quality: QualityId;
}

export interface AppConfig {
  configured: boolean;
  providerCount: number;
  models: ModelInfo[];
  defaults: GenerationDefaults;
  maxReferences: number;
  maxUploadMb: number;
  maxPromptChars: number;
}

export interface ImageReference {
  id: string;
  url: string;
  mimeType: string;
  width: number;
  height: number;
  originalName?: string;
}

export interface ImageRecord {
  id: string;
  prompt: string;
  url: string;
  thumbnailUrl: string;
  filename: string;
  mimeType: string;
  bytes: number;
  width: number;
  height: number;
  size: string;
  ratio: RatioId;
  resolution: ResolutionId;
  quality: QualityId;
  model: string;
  providerId?: string;
  providerName?: string;
  favorite: boolean;
  createdAt: string;
  references: ImageReference[];
  revisedPrompt?: string;
}

export interface ImageListResponse {
  items: ImageRecord[];
  total: number;
  offset: number;
  limit: number;
  hasMore: boolean;
}

export interface GenerateRequest {
  prompt: string;
  providerId: string;
  model: string;
  ratio: RatioId;
  resolution: ResolutionId;
  quality: QualityId;
  referenceIds: string[];
}

export type JobStatus = "queued" | "generating" | "done" | "error";

export interface SubmitGeneration extends GenerateRequest {
  sessionId: string;
  submissionId: string;
  batchSize: 1 | 2 | 3 | 4;
}

export interface GenerateResponse {
  sessionId: string;
  submissionId: string;
}

export interface ActiveGeneration {
  id: number;
  sessionId?: string;
  title: string;
  prompt: string;
  providerName: string;
  status: "queued" | "generating";
}

export const DEFAULT_PROVIDER_RPM = 3;
export const MAX_PROVIDER_RPM = 600;
export const MAX_PROVIDER_TIMEOUT_SECONDS = 900;

export interface UploadReferencesResponse {
  references: ImageReference[];
}

export interface ApiErrorPayload {
  error: {
    code: string;
    message: string;
    detail?: string;
  };
}

export interface ChatUserMessage {
  id: string;
  role: "user";
  text: string;
  references: ImageReference[];
  createdAt: string;
}

export interface ChatResultItem {
  id: string;
  status: JobStatus;
  /** Set for new generations/retries so the elapsed timer survives remounts. */
  startedAt?: string;
  image?: ImageRecord;
  error?: {
    message: string;
    detail?: string;
  };
}

export interface ChatAssistantMessage {
  id: string;
  role: "assistant";
  status: JobStatus;
  providerName?: string;
  /** Grouped results for a single assistant response. Legacy messages use image/status. */
  items?: ChatResultItem[];
  /** Legacy per-image assistant messages created before grouped batch results. */
  batchIndex?: number;
  batchSize?: number;
  /** Legacy single result; new generations store results in items. */
  image?: ImageRecord;
  error?: {
    message: string;
    detail?: string;
  };
  request: GenerateRequest;
  createdAt: string;
}

export type ChatMessage = ChatUserMessage | ChatAssistantMessage;

export interface ChatSession {
  id: string;
  title: string;
  messages: ChatMessage[];
  createdAt: string;
  updatedAt: string;
}

export interface StudioSnapshot {
  revision: number;
  libraryRevision: number;
  sessions: ChatSession[];
  active: ActiveGeneration[];
}

export const MATERIAL_CATEGORIES = ["person", "pose", "costume"] as const;
export type MaterialCategory = (typeof MATERIAL_CATEGORIES)[number];

export type GalleryFilterField = "section" | "hairLength" | "hairStyle" | "system"
  | "classification" | "view" | "collection" | "tag";
export type GalleryFilters = Partial<Record<GalleryFilterField, string>>;
export type GalleryFilterOptions = Partial<Record<GalleryFilterField, string[]>>;
export type PoseImageKind = "model" | "depth";

export interface GalleryMaterial {
  id: string;
  category: MaterialCategory;
  source: "builtin" | "local";
  name: string;
  description: string;
  thumbnailUrl: string;
  originalUrl: string;
  view?: string;
  poseImage?: PoseImageKind;
  hairDescription?: string;
}

export interface GalleryMaterialGroup {
  id: string;
  name: string;
  defaultId: string;
  code?: string;
  details?: GalleryFilterOptions;
  variants: GalleryMaterial[];
}

export interface GallerySearch {
  favorites?: string[];
  restore?: string[];
}

export interface GalleryMaterialsResponse {
  restored?: GalleryMaterial[][];
  groups: GalleryMaterialGroup[];
  options: GalleryFilterOptions;
  total: number;
  builtinStatus: "ready" | "unconfigured" | "unavailable";
}

export interface PromptTemplate {
  id: string;
  name: string;
  body: string;
}

export interface StylePreset {
  id: string;
  name: string;
  description: string;
}

export interface CreativeSettings {
  revision: number;
  activeTemplateId: string;
  templates: PromptTemplate[];
  styles: StylePreset[];
}

export interface PrepareGalleryDraft {
  materialIds: string[];
  styleId: string | null;
}

export interface GalleryDraft {
  prompt: string;
  references: ImageReference[];
}

export interface GalleryDraftPlan {
  prompt: string;
  materials: GalleryMaterial[];
}

export interface MaterialDetailsInput {
  name: string;
  description: string;
}
