import {
  DEFAULT_QUALITY,
  DEFAULT_RATIO,
  DEFAULT_RESOLUTION,
} from "../../shared/constants";
import type {
  ChatAssistantMessage,
  ChatMessage,
  ChatResultItem,
  ChatSession,
  GenerationSettings,
} from "../types";
import { normalizeBatchSize } from "./batch";
import { aggregateResultStatus } from "./chat";

const SESSIONS_KEY = "iris.sessions.v1";
const SETTINGS_KEY = "iris.settings.v1";

function createId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `id-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
}

export function createSession(title = "新的创作"): ChatSession {
  const now = new Date().toISOString();
  return {
    id: createId(),
    title,
    messages: [],
    createdAt: now,
    updatedAt: now,
  };
}

export function createLocalId(): string {
  return createId();
}

export function titleFromPrompt(prompt: string): string {
  const oneLine = prompt.replace(/\s+/g, " ").trim();
  if (!oneLine) return "新的创作";
  const chars = Array.from(oneLine);
  return chars.length > 22 ? `${chars.slice(0, 22).join("")}…` : oneLine;
}

function normalizeGeneratingMessages(messages: ChatMessage[]): ChatMessage[] {
  return messages.map((message): ChatMessage => {
    if (message.role !== "assistant") return message;

    if (message.items && message.items.length > 0) {
      const items = message.items.map((item): ChatResultItem =>
        item.status === "generating"
          ? {
              ...item,
              status: "error",
              error: { message: "上次生成被中断，请重新尝试。" },
            }
          : item,
      );
      return { ...message, items, status: aggregateResultStatus(items) };
    }

    if (message.status !== "generating") return message;
    const interrupted: ChatAssistantMessage = {
      ...message,
      status: "error",
      error: { message: "上次生成被中断，请重新尝试。" },
    };
    return interrupted;
  });
}

function isLegacyBatchStart(
  message: ChatMessage,
): message is ChatAssistantMessage & { batchIndex: 1; batchSize: number } {
  return (
    message.role === "assistant" &&
    !message.items &&
    typeof message.batchSize === "number" &&
    message.batchSize > 1 &&
    message.batchIndex === 1
  );
}

/** Merge batches stored as adjacent legacy assistant messages into one grouped message. */
function mergeLegacyBatchMessages(messages: ChatMessage[]): ChatMessage[] {
  const merged: ChatMessage[] = [];
  let index = 0;

  while (index < messages.length) {
    const message = messages[index];
    if (!isLegacyBatchStart(message)) {
      merged.push(message);
      index += 1;
      continue;
    }

    const batch: ChatAssistantMessage[] = [message];
    let cursor = index + 1;
    while (batch.length < message.batchSize && cursor < messages.length) {
      const candidate = messages[cursor];
      if (candidate.role !== "assistant" || candidate.items) break;
      if (
        candidate.batchIndex !== batch.length + 1 ||
        candidate.batchSize !== message.batchSize ||
        candidate.createdAt !== message.createdAt ||
        candidate.request.prompt !== message.request.prompt
      ) {
        break;
      }
      batch.push(candidate);
      cursor += 1;
    }

    if (batch.length !== message.batchSize) {
      merged.push(message);
      index += 1;
      continue;
    }

    const items: ChatResultItem[] = batch.map((entry) => ({
      id: entry.id,
      status: entry.status,
      ...(entry.image ? { image: entry.image } : {}),
      ...(entry.error ? { error: entry.error } : {}),
    }));
    merged.push({
      ...message,
      items,
      status: aggregateResultStatus(items),
      image: undefined,
      error: undefined,
      batchIndex: undefined,
      batchSize: undefined,
    });
    index = cursor;
  }

  return merged;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

function isSession(value: unknown): value is ChatSession {
  if (!isRecord(value)) return false;
  return (
    typeof value.id === "string" &&
    typeof value.title === "string" &&
    Array.isArray(value.messages) &&
    typeof value.createdAt === "string" &&
    typeof value.updatedAt === "string"
  );
}

function isMessage(value: unknown): value is ChatMessage {
  if (!isRecord(value)) return false;
  if (value.role === "user") {
    return typeof value.id === "string" && typeof value.text === "string";
  }
  return value.role === "assistant" && typeof value.id === "string" && isRecord(value.request);
}

function normalizeResultItems(value: unknown): ChatResultItem[] | undefined {
  if (!Array.isArray(value)) return undefined;
  const items: ChatResultItem[] = [];
  for (const candidate of value) {
    if (!isRecord(candidate) || typeof candidate.id !== "string") continue;
    if (
      candidate.status !== "generating" &&
      candidate.status !== "done" &&
      candidate.status !== "error"
    ) {
      continue;
    }
    items.push(candidate as unknown as ChatResultItem);
  }
  return items.length > 0 ? items : undefined;
}

function withNormalizedItems(message: ChatMessage): ChatMessage {
  if (message.role !== "assistant") return message;
  return { ...message, items: normalizeResultItems(message.items) };
}

export function loadSessions(): ChatSession[] {
  try {
    const raw = localStorage.getItem(SESSIONS_KEY);
    if (!raw) return [];
    const parsed: unknown = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const sessions = parsed
      .filter(isSession)
      .map((session) => ({
        ...session,
        messages: mergeLegacyBatchMessages(
          normalizeGeneratingMessages(
            session.messages.filter(isMessage).map(withNormalizedItems),
          ),
        ),
      }))
      .sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt));
    const withMessages = sessions.filter((session) => session.messages.length > 0);
    return withMessages.length > 0 ? withMessages : sessions.slice(0, 1);
  } catch {
    return [];
  }
}

export function saveSessions(sessions: ChatSession[]): void {
  try {
    localStorage.setItem(SESSIONS_KEY, JSON.stringify(sessions));
  } catch {
    // localStorage can be unavailable or full. The image library remains intact server-side.
  }
}

export function loadSettings(): GenerationSettings {
  try {
    const raw = localStorage.getItem(SETTINGS_KEY);
    if (!raw) {
      return {
        providerId: "",
        model: "",
        ratio: DEFAULT_RATIO,
        resolution: DEFAULT_RESOLUTION,
        quality: DEFAULT_QUALITY,
        batchSize: 1,
      };
    }
    const parsed: unknown = JSON.parse(raw);
    if (!isRecord(parsed)) throw new Error("invalid settings");
    return {
      providerId: typeof parsed.providerId === "string" ? parsed.providerId : "",
      model: typeof parsed.model === "string" ? parsed.model : "",
      ratio: (parsed.ratio as GenerationSettings["ratio"]) ?? DEFAULT_RATIO,
      resolution: (parsed.resolution as GenerationSettings["resolution"]) ?? DEFAULT_RESOLUTION,
      quality: (parsed.quality as GenerationSettings["quality"]) ?? DEFAULT_QUALITY,
      batchSize: normalizeBatchSize(parsed.batchSize),
    };
  } catch {
    return {
      providerId: "",
      model: "",
      ratio: DEFAULT_RATIO,
      resolution: DEFAULT_RESOLUTION,
      quality: DEFAULT_QUALITY,
      batchSize: 1,
    };
  }
}

export function saveSettings(settings: GenerationSettings): void {
  try {
    localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
  } catch {
    // Non-critical preference.
  }
}
