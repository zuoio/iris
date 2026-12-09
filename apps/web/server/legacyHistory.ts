import type { ChatResultItem, ChatSession, GenerateRequest } from "../shared/types";
import { AppError } from "./errors";

export interface LegacyItem extends Pick<ChatResultItem, "id" | "status" | "startedAt" | "error"> {
  imageId?: string;
}

type LegacyMessage = { id: string; createdAt: string } & (
  { role: "user"; text: string; referenceIds: string[] }
  | { role: "assistant"; request: GenerateRequest; providerName?: string; items: LegacyItem[] }
);

export interface LegacySession extends Omit<ChatSession, "messages"> {
  messages: LegacyMessage[];
}

function invalidHistory(): never {
  throw new AppError(400, "INVALID_HISTORY", "旧对话记录格式不正确，原记录未被修改。");
}

export function parseLocalId(value: unknown, allowMessagePrefix = false): string {
  if (typeof value !== "string" || !(allowMessagePrefix ? /^(?:[au]:)?[\w-]{1,100}$/ : /^[\w-]{1,100}$/).test(value)) {
    throw new AppError(400, "INVALID_ID", "对话或任务 ID 格式不正确。");
  }
  return value;
}

function record(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) invalidHistory();
  return value as Record<string, unknown>;
}

function timestamp(value: unknown): string {
  if (typeof value !== "string" || !Number.isFinite(Date.parse(value))) invalidHistory();
  return new Date(value).toISOString();
}

// Only identifiers are imported for images and references; SQLite remains authoritative for their metadata.
function referenceId(value: unknown): string {
  return parseLocalId(record(value).id);
}

function parseItem(value: unknown): LegacyItem {
  const row = record(value);
  const { status } = row;
  if (status !== "done" && status !== "error" && status !== "generating" && status !== "queued") invalidHistory();
  const img = row.image ? record(row.image) : undefined;
  const error = row.error ? record(row.error) : undefined;
  return { id: parseLocalId(row.id), status, startedAt: row.startedAt ? timestamp(row.startedAt) : undefined,
    imageId: img ? parseLocalId(img.id) : undefined,
    error: typeof error?.message === "string" ? { message: error.message.slice(0, 500),
      detail: typeof error.detail === "string" ? error.detail.slice(0, 1_500) : undefined } : undefined };
}

export function parseLegacySession(value: unknown, parseRequest: (value: unknown) => GenerateRequest): LegacySession {
  const row = record(value);
  const id = parseLocalId(row.id);
  if (!Array.isArray(row.messages) || typeof row.title !== "string") invalidHistory();
  const seen = new Set<string>();
  const messages = row.messages.map((entry): LegacyMessage => {
    const message = record(entry);
    const messageId = parseLocalId(message.id);
    if (seen.has(messageId)) invalidHistory();
    seen.add(messageId);
    const createdAt = timestamp(message.createdAt ?? row.createdAt);
    if (message.role === "user" && typeof message.text === "string") {
      const references = Array.isArray(message.references) ? message.references : [];
      return { id: messageId, createdAt, role: "user", text: message.text,
        referenceIds: references.slice(0, 4).map(referenceId) };
    }
    if (message.role !== "assistant") invalidHistory();
    const items = Array.isArray(message.items) && message.items.length ? message.items.slice(0, 4).map(parseItem) : [parseItem(message)];
    if (new Set(items.map((item) => item.id)).size !== items.length) invalidHistory();
    const image = message.image ? record(message.image) : undefined;
    const providerName = message.providerName ?? image?.providerName;
    return { id: messageId, createdAt, role: "assistant", items, request: parseRequest(message.request),
      providerName: typeof providerName === "string" ? providerName.slice(0, 60) : undefined };
  });
  return { id, title: Array.from(row.title.trim()).slice(0, 60).join("") || "旧对话",
    messages, createdAt: timestamp(row.createdAt), updatedAt: timestamp(row.updatedAt) };
}
