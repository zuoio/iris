import type { ChatAssistantMessage, ChatResultItem } from "../types";

/** Derive the aggregate status of a grouped assistant response from its result items. */
export function aggregateResultStatus(
  items: ChatResultItem[],
): ChatAssistantMessage["status"] {
  if (items.some((item) => item.status === "generating")) return "generating";
  if (items.some((item) => item.status === "queued")) return "queued";
  if (items.length > 0 && items.every((item) => item.status === "error")) return "error";
  return "done";
}
