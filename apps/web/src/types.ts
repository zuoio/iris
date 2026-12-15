import type { QualityId, RatioId, ResolutionId } from "../shared/constants";
import type { ImageRecord, ImageReference } from "../shared/types";

export type View = "create" | "library" | "gallery";
export type ToastTone = "success" | "error" | "info";

export type BatchSize = 1 | 2 | 3 | 4;

export interface GenerationSettings {
  providerId: string;
  model: string;
  ratio: RatioId;
  resolution: ResolutionId;
  quality: QualityId;
  batchSize: BatchSize;
}

export interface ToastMessage {
  id: string;
  message: string;
  tone: ToastTone;
}

export type { ChatAssistantMessage, ChatMessage, ChatResultItem, ChatSession, ChatUserMessage } from "../shared/types";

export interface DraftAttachment {
  localId: string;
  name: string;
  size: number;
  previewUrl: string;
  file?: File;
  materialId?: string;
  status: "uploading" | "ready" | "error";
  reference?: ImageReference;
  error?: string;
}

export interface FavoriteChange {
  image: ImageRecord;
}
