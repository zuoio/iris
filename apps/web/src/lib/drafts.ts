import type { DraftAttachment, GenerationSettings } from "../types";

export interface ComposerDraft {
  prompt: string;
  attachments: DraftAttachment[];
  settings?: GenerationSettings;
}

const prefix = "iris.composer.v1:";
export const NEW_DRAFT = "new";
const fallback = new Map<string, string | null>();

export function draftSnapshot(owner: string) {
  if (fallback.has(owner)) return fallback.get(owner);
  try { return localStorage.getItem(prefix + owner); }
  catch { return null; }
}

export function readDraft(owner: string): ComposerDraft | undefined {
  const raw = draftSnapshot(owner);
  if (!raw) return;
  try {
    const draft: ComposerDraft = JSON.parse(raw);
    if (typeof draft.prompt !== "string" || !Array.isArray(draft.attachments) || draft.attachments.length > 4) return;
    for (const item of draft.attachments) {
      if (typeof item.localId !== "string" || typeof item.name !== "string" || typeof item.previewUrl !== "string") return;
      if (item.reference && typeof item.reference.id === "string" && item.reference.url.startsWith("/files/references/")) {
        item.status = "ready";
        item.previewUrl = item.reference.url;
      } else {
        // Never replay a file upload. Gallery slots can be acquired individually on demand.
        item.status = "error";
        item.error = item.materialId ? "素材准备中断，请重试或移除。" : "上传中断，请移除后重新添加。";
      }
    }
    return draft;
  } catch { return; }
}

export function writeDraft(owner: string, draft?: ComposerDraft) {
  const raw = draft && (draft.prompt || draft.attachments.length) ? JSON.stringify({
    prompt: draft.prompt, settings: draft.settings,
    attachments: draft.attachments.map(({ localId, name, size, materialId, previewUrl, reference }) => ({
      localId, name, size, materialId, reference, previewUrl: previewUrl.startsWith("blob:") ? "" : previewUrl,
    })),
  }) : null;
  try {
    if (raw) localStorage.setItem(prefix + owner, raw);
    else localStorage.removeItem(prefix + owner);
    fallback.delete(owner);
    return true;
  } catch {
    fallback.set(owner, raw);
    return false;
  }
}
