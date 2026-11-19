import type { QualityId, RatioId, ResolutionId } from "../shared/constants";
import type { GenerateRequest, ImageRecord, ImageReference } from "../shared/types";

export type View = "create" | "library";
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

export interface ChatUserMessage {
  id: string;
  role: "user";
  text: string;
  references: ImageReference[];
  createdAt: string;
}

export interface ChatAssistantMessage {
  id: string;
  role: "assistant";
  status: "generating" | "done" | "error";
  providerName?: string;
  /** 1-based position and total when the prompt was submitted as a batch. */
  batchIndex?: number;
  batchSize?: number;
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

export interface DraftAttachment {
  localId: string;
  name: string;
  size: number;
  previewUrl: string;
  file?: File;
  status: "uploading" | "ready" | "error";
  reference?: ImageReference;
  error?: string;
}

export interface FavoriteChange {
  image: ImageRecord;
}
