import type {
  ActiveGeneration, ChatMessage, ChatResultItem, ChatSession, GenerateRequest, ImageReference,
  JobStatus, StudioSnapshot, SubmitGeneration,
} from "../shared/types";
import { IrisDatabase } from "./database";
import { AppError } from "./errors";
import type { LegacyItem, LegacySession } from "./legacyHistory";
import { LibraryStore } from "./store";

interface SessionRow extends Omit<ChatSession, "messages"> {
  deleted: number;
}

interface MessageRow {
  sessionId: string;
  id: string;
  role: ChatMessage["role"];
  createdAt: string;
  text: string;
  providerId: string | null;
  providerName: string | null;
  model: string | null;
  ratio: GenerateRequest["ratio"] | null;
  resolution: GenerateRequest["resolution"] | null;
  quality: GenerateRequest["quality"] | null;
}

interface JobRow {
  seq: number;
  sessionId: string;
  messageId: string;
  id: string;
  status: JobStatus;
  startedAt: string | null;
  imageId: string | null;
  errorMessage: string | null;
  errorDetail: string | null;
}

export interface QueuedJob {
  seq: number;
  providerId: string;
}

const WINDOW_MS = 60_000;

export class StudioStore {
  constructor(private readonly db: IrisDatabase, private readonly library: LibraryStore) {}

  hasSubmission(sessionId: string, submissionId: string): boolean {
    return Boolean(this.db.get("SELECT 1 FROM chat_messages WHERE sessionId = ? AND id = ?", sessionId, `a:${submissionId}`));
  }

  submit(input: SubmitGeneration, providerName: string): void {
    this.db.transaction(() => {
      if (this.hasSubmission(input.sessionId, input.submissionId)) return;
      const { sessionId, submissionId, prompt, referenceIds } = input;
      const now = new Date().toISOString();
      const title = Array.from(prompt.replace(/\s+/g, " "));
      this.db.run(`INSERT INTO chat_sessions(id, title, createdAt, updatedAt) VALUES (?, ?, ?, ?)
        ON CONFLICT(id) DO NOTHING`, sessionId, title.length > 22 ? `${title.slice(0, 22).join("")}…` : title.join(""), now, now);
      this.requireSession(sessionId);
      const position = this.db.get<{ position: number }>(
        "SELECT coalesce(max(position), -1) + 1 AS position FROM chat_messages WHERE sessionId = ?", sessionId,
      )?.position ?? 0;
      const assistantId = `a:${submissionId}`;
      this.insertMessage(sessionId, `u:${submissionId}`, position, "user", now, prompt, referenceIds);
      this.insertMessage(sessionId, assistantId, position + 1, "assistant", now, prompt, referenceIds, input, providerName);
      for (let index = 0; index < input.batchSize; index += 1) {
        this.insertJob(sessionId, assistantId, String(index + 1), index, now, "queued");
      }
      this.touch(sessionId, now);
    });
  }

  private insertMessage(sessionId: string, id: string, position: number, role: ChatMessage["role"],
    createdAt: string, text: string, referenceIds: string[], request?: GenerateRequest, providerName?: string): void {
    this.db.run("INSERT INTO chat_messages VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
      sessionId, id, position, role, createdAt, text, request?.providerId ?? null, providerName ?? null,
      request?.model ?? null, request?.ratio ?? null, request?.resolution ?? null, request?.quality ?? null);
    referenceIds.forEach((referenceId, index) => this.db.run(`INSERT INTO message_reference_links
      SELECT ?, ?, ?, id FROM image_references WHERE id = ?`, sessionId, id, index, referenceId));
  }

  private insertJob(sessionId: string, messageId: string, id: string, position: number, submitted: string,
    status: JobStatus, item?: LegacyItem): void {
    const imageId = item?.imageId && this.library.getImage(item.imageId) ? item.imageId : null;
    this.db.run(`INSERT INTO generation_jobs (id, sessionId, messageId, position, queueOrder, submittedAt,
      startedAt, status, imageId, errorMessage, errorDetail) VALUES (?, ?, ?, ?,
      (SELECT coalesce(max(queueOrder), 0) + 1 FROM generation_jobs), ?, ?, ?, ?, ?, ?)`, id, sessionId,
    messageId, position, submitted, item?.startedAt ?? null, status, imageId,
    item?.error?.message ?? null, item?.error?.detail ?? null);
  }

  /** Existing session IDs, including deletions, win over copies in older browser profiles. */
  importHistory(sessions: LegacySession[]): void {
    this.db.transaction(() => {
      for (const session of sessions) {
        if (!session.messages.length || !this.db.run(`INSERT INTO chat_sessions(id, title, createdAt, updatedAt)
          VALUES (?, ?, ?, ?) ON CONFLICT(id) DO NOTHING`, session.id, session.title, session.createdAt, session.updatedAt).changes) continue;
        session.messages.forEach((message, position) => {
          if (message.role === "user") {
            this.insertMessage(session.id, message.id, position, "user", message.createdAt, message.text,
              message.referenceIds);
            return;
          }
          this.insertMessage(session.id, message.id, position, "assistant", message.createdAt, message.request.prompt,
            message.request.referenceIds, message.request, message.providerName);
          message.items.forEach((item, index) => {
            const interrupted = item.status === "generating" || item.status === "queued";
            this.insertJob(session.id, message.id, item.id, index, message.createdAt, interrupted ? "error" : item.status,
              interrupted ? { ...item, error: { message: "上次生成被中断，请重新尝试。" } } : item);
          });
        });
      }
    });
  }

  rename(id: string, title: string): void {
    this.requireSession(id);
    this.db.run("UPDATE chat_sessions SET title = ? WHERE id = ?", title, id);
  }

  delete(id: string): void {
    this.db.transaction(() => {
      this.requireSession(id);
      // In-flight or queued work still owns its request; purge messages after the last job finishes.
      this.db.run("UPDATE chat_sessions SET deleted = 1, title = '' WHERE id = ?", id);
      this.purgeDeleted(id);
    });
  }

  private purgeDeleted(id?: string): void {
    this.db.run(`DELETE FROM chat_messages WHERE sessionId IN (SELECT s.id FROM chat_sessions s
      WHERE s.deleted = 1 ${id ? "AND s.id = ?" : ""} AND NOT EXISTS (SELECT 1 FROM generation_jobs j
      WHERE j.sessionId = s.id AND j.status IN ('queued', 'generating')))`, ...(id ? [id] : []));
  }

  retryRequest(sessionId: string, messageId: string, itemId: string): { job: JobRow; request: GenerateRequest } {
    this.requireSession(sessionId);
    const job = this.db.get<JobRow>(`SELECT * FROM generation_jobs WHERE sessionId = ? AND messageId = ? AND id = ?`,
      sessionId, messageId, itemId);
    if (!job) throw new AppError(404, "JOB_NOT_FOUND", "生成任务不存在。");
    if (job.status !== "error" && !(job.status === "done" && !job.imageId)) {
      throw new AppError(409, "JOB_NOT_FAILED", "只有失败或作品已删除的任务可以重试。");
    }
    return { job, request: this.requestFor(job) };
  }

  retry(job: JobRow, request: GenerateRequest, providerName: string): void {
    this.db.transaction(() => {
      this.db.run(`UPDATE chat_messages SET providerId = ?, model = ?, providerName = coalesce(providerName, ?) WHERE sessionId = ? AND id = ?`,
        request.providerId, request.model, providerName, job.sessionId, job.messageId);
      const now = new Date().toISOString();
      this.db.run(`UPDATE generation_jobs SET status = 'queued', submittedAt = ?, startedAt = NULL,
        queueOrder = (SELECT coalesce(max(queueOrder), 0) + 1 FROM generation_jobs), imageId = NULL,
        errorMessage = NULL, errorDetail = NULL WHERE seq = ?`, now, job.seq);
      this.touch(job.sessionId, now);
    });
  }

  queuedProviders(): { providerId: string }[] {
    return this.db.all(`SELECT DISTINCT m.providerId FROM generation_jobs j JOIN chat_messages m
      ON m.sessionId = j.sessionId AND m.id = j.messageId WHERE j.status = 'queued'`);
  }

  nextJob(providerId: string): JobRow | undefined {
    return this.db.get(`SELECT j.* FROM generation_jobs j JOIN chat_messages m
      ON m.sessionId = j.sessionId AND m.id = j.messageId WHERE j.status = 'queued' AND m.providerId = ?
      ORDER BY j.queueOrder LIMIT 1`, providerId);
  }

  hasCapacity(providerId: string, rpm: number, now = Date.now()): boolean {
    const row = this.db.get<{ count: number }>(`SELECT count(*) AS count FROM provider_dispatches
      WHERE providerId = ? AND startedMs > ?`, providerId, now - WINDOW_MS);
    return (row?.count ?? 0) < rpm;
  }

  claim(job: JobRow, providerId: string, rpm: number): boolean {
    return this.db.transaction(() => {
      const now = Date.now();
      if (!this.hasCapacity(providerId, rpm, now)) return false;
      if (!this.db.run(`UPDATE generation_jobs SET status = 'generating', startedAt = ?
        WHERE seq = ? AND status = 'queued'`, new Date(now).toISOString(), job.seq).changes) return false;
      this.db.run("INSERT INTO provider_dispatches VALUES (?, ?)", providerId, now);
      return true;
    });
  }

  pruneDispatches(): void {
    this.db.run("DELETE FROM provider_dispatches WHERE startedMs <= ?", Date.now() - WINDOW_MS);
  }

  /** A request may already have reached the upstream; don't auto-retry a running job after a restart. */
  recover(): void {
    this.db.transaction(() => {
      this.db.run(`UPDATE generation_jobs SET status = 'error', errorMessage = ? WHERE status = 'generating'`,
        "本地服务在生成时重启，无法确认上游结果。请手动重试。");
      this.purgeDeleted();
    });
  }

  complete(job: JobRow, imageId: string): void {
    this.db.run("UPDATE generation_jobs SET status = 'done', imageId = ? WHERE seq = ?", imageId, job.seq);
    this.touch(job.sessionId);
    this.purgeDeleted(job.sessionId);
  }

  fail(job: JobRow, message: string, detail?: string): void {
    this.db.transaction(() => {
      this.db.run("UPDATE generation_jobs SET status = 'error', errorMessage = ?, errorDetail = ? WHERE seq = ?",
        message, detail ?? null, job.seq);
      this.touch(job.sessionId);
      this.purgeDeleted(job.sessionId);
    });
  }

  snapshot(since: number): StudioSnapshot | undefined {
    const revision = this.db.get<Pick<StudioSnapshot, "revision" | "libraryRevision">>("SELECT revision, libraryRevision FROM studio_revision");
    if (!revision || revision.revision === since) return undefined;
    const sessions = this.db.all<SessionRow>("SELECT * FROM chat_sessions WHERE deleted = 0 ORDER BY updatedAt DESC, rowid DESC")
      .map(({ deleted: _deleted, ...session }) => ({ ...session, messages: this.messages(session.id) }));
    const active = this.db.all<ActiveGeneration & { deleted: number }>(`SELECT j.seq AS id, s.id AS sessionId, s.deleted,
      s.title, m.text AS prompt, coalesce(m.providerName, '') AS providerName, j.status
      FROM generation_jobs j JOIN chat_messages m ON m.sessionId = j.sessionId AND m.id = j.messageId
      JOIN chat_sessions s ON s.id = j.sessionId WHERE j.status IN ('generating','queued')
      ORDER BY j.status, j.queueOrder`).map(({ deleted, ...job }) => deleted
      ? { ...job, sessionId: undefined, title: "已删除的对话" } : job);
    return { ...revision, sessions, active };
  }

  private messages(sessionId: string): ChatMessage[] {
    return this.db.all<MessageRow>("SELECT * FROM chat_messages WHERE sessionId = ? ORDER BY position", sessionId)
      .map((row): ChatMessage => {
        const references = this.referenceIds(row).flatMap((id): ImageReference[] => {
          const reference = this.library.getReference(id);
          return reference ? [reference] : [];
        });
        if (row.role === "user") return { id: row.id, role: "user", text: row.text, createdAt: row.createdAt, references };
        const items = this.db.all<JobRow>(`SELECT * FROM generation_jobs WHERE sessionId = ? AND messageId = ?
          ORDER BY position`, sessionId, row.id).map((job): ChatResultItem => {
          const image = job.imageId ? this.library.getImage(job.imageId) : undefined;
          const deleted = job.status === "done" && !image;
          return { id: job.id, status: deleted ? "error" : job.status, startedAt: job.startedAt ?? undefined, image,
            error: job.errorMessage ? { message: job.errorMessage, detail: job.errorDetail ?? undefined }
              : deleted ? { message: "这张作品已从作品库删除。" } : undefined };
        });
        const status = items.some((item) => item.status === "generating") ? "generating"
          : items.some((item) => item.status === "queued") ? "queued"
          : items.every((item) => item.status === "error") ? "error" : "done";
        return { id: row.id, role: "assistant", createdAt: row.createdAt, providerName: row.providerName ?? undefined,
          status, items, request: this.toRequest(row) };
      });
  }

  private referenceIds(row: MessageRow): string[] {
    return this.db.all<{ referenceId: string }>(`SELECT referenceId FROM message_reference_links
      WHERE sessionId = ? AND messageId = ? ORDER BY position`, row.sessionId, row.id).map((entry) => entry.referenceId);
  }

  requestFor(job: JobRow): GenerateRequest {
    const row = this.db.get<MessageRow>("SELECT * FROM chat_messages WHERE sessionId = ? AND id = ?", job.sessionId, job.messageId);
    if (!row) throw new Error("Missing generation request");
    return this.toRequest(row);
  }

  private toRequest(row: MessageRow): GenerateRequest {
    if (!row.model || !row.ratio || !row.resolution || !row.quality) throw new Error("Incomplete generation request");
    return { prompt: row.text, providerId: row.providerId ?? "", model: row.model,
      ratio: row.ratio, resolution: row.resolution, quality: row.quality, referenceIds: this.referenceIds(row) };
  }

  private requireSession(id: string): void {
    if (!this.db.get("SELECT 1 FROM chat_sessions WHERE id = ? AND deleted = 0", id)) {
      throw new AppError(404, "SESSION_NOT_FOUND", "创作对话不存在或已删除。");
    }
  }

  private touch(sessionId: string, now = new Date().toISOString()): void {
    this.db.run("UPDATE chat_sessions SET updatedAt = ? WHERE id = ?", now, sessionId);
  }
}
