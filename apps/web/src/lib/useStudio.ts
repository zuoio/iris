import { useCallback, useEffect, useRef, useState } from "react";
import type { StudioSnapshot } from "../../shared/types";
import { fetchStudio, importSession, ClientApiError } from "../api";
import type { ToastTone } from "../types";
import { errorMessage } from "./format";
import { loadSessions } from "./storage";

export function useStudio(notify: (message: string, tone: ToastTone) => void) {
  const [snapshot, setSnapshot] = useState<StudioSnapshot | null>(null);
  const refreshRef = useRef<() => void>(() => undefined);
  const refresh = useCallback(() => refreshRef.current(), []);

  useEffect(() => {
    const controller = new AbortController();
    const legacy = loadSessions().filter((session) => session.messages.length > 0);
    let revision = -1;
    let busy = false;
    let pollAgain = false;
    let disconnected = false;
    let nextImport = 0;
    let importFailures = 0;

    const sync = async () => {
      if (controller.signal.aborted || busy) return;
      busy = true;
      try {
        const data = await fetchStudio(revision, controller.signal);
        if (controller.signal.aborted) return;
        if (data) {
          revision = data.revision;
          setSnapshot(data);
        }
        // Import one session per request; an exported history can outgrow the API body limit.
        while (nextImport < legacy.length && !controller.signal.aborted) {
          try {
            await importSession(legacy[nextImport], controller.signal);
          } catch (error) {
            if (!(error instanceof ClientApiError) || error.status === 0 || error.status >= 500) throw error;
            importFailures += 1;
          }
          nextImport += 1;
          pollAgain = true;
        }
        disconnected = false;
        if (importFailures > 0) {
          notify(`有 ${importFailures} 个旧对话未能导入，原记录仍保留在此浏览器。`, "error");
          importFailures = 0;
        }
      } catch (error) {
        if (!controller.signal.aborted && !disconnected) {
          disconnected = true;
          notify(`暂时无法同步创作记录：${errorMessage(error)}`, "error");
        }
      } finally {
        busy = false;
        if (pollAgain) {
          pollAgain = false;
          void sync();
        }
      }
    };
    refreshRef.current = () => {
      if (busy) pollAgain = true;
      else void sync();
    };
    const timer = window.setInterval(() => void sync(), 2_000);
    const onFocus = () => void sync();
    window.addEventListener("focus", onFocus);
    void sync();
    return () => {
      controller.abort();
      window.clearInterval(timer);
      window.removeEventListener("focus", onFocus);
      refreshRef.current = () => undefined;
    };
  }, [notify]);

  return { snapshot, refresh };
}
