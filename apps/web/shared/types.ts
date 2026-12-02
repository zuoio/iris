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

export interface GenerateResponse {
  image: ImageRecord;
}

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
