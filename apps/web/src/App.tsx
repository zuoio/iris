import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AlertCircle, RefreshCw } from "lucide-react";
import { QUALITY_OPTIONS, RATIO_OPTIONS, RESOLUTION_OPTIONS } from "../shared/constants";
import type {
  AppConfig,
  GenerateRequest,
  ImageRecord,
  ImageReference,
} from "../shared/types";
import {
  fetchConfig,
  fetchImages,
  generateImage,
  setImageFavorite,
  ClientApiError,
} from "./api";
import { BrandMark } from "./components/BrandMark";
import { ProviderSettingsDialog } from "./components/ProviderSettingsDialog";
import { ChatView } from "./components/ChatView";
import { ConfirmDialog } from "./components/ConfirmDialog";
import { LibraryView } from "./components/LibraryView";
import { Sidebar } from "./components/Sidebar";
import { ToastViewport } from "./components/ToastViewport";
import { Topbar } from "./components/Topbar";
import { normalizeBatchSize } from "./lib/batch";
import { aggregateResultStatus } from "./lib/chat";
import { errorMessage } from "./lib/format";
import {
  createLocalId,
  createSession,
  loadSessions,
  loadSettings,
  saveSessions,
  saveSettings,
  titleFromPrompt,
} from "./lib/storage";
import type {
  ChatAssistantMessage,
  ChatResultItem,
  ChatSession,
  ChatUserMessage,
  GenerationSettings,
  ToastMessage,
  ToastTone,
  View,
} from "./types";

function ensureSessions(): ChatSession[] {
  const loaded = loadSessions();
  // Every page entry starts in a fresh draft; stored drafts without messages are stale.
  return [createSession(), ...loaded.filter((session) => session.messages.length > 0)];
}

function normalizeSettings(settings: GenerationSettings, config: AppConfig): GenerationSettings {
  const selectedModel =
    config.models.find(
      (item) => item.providerId === settings.providerId && item.id === settings.model,
    ) ??
    config.models.find((item) => item.id === settings.model) ??
    config.models.find(
      (item) =>
        item.providerId === config.defaults.providerId && item.id === config.defaults.model,
    ) ??
    config.models[0];

  const ratio = RATIO_OPTIONS.some((option) => option.id === settings.ratio)
    ? settings.ratio
    : config.defaults.ratio;
  const resolution = RESOLUTION_OPTIONS.some((option) => option.id === settings.resolution)
    ? settings.resolution
    : config.defaults.resolution;
  const quality =
    selectedModel?.qualities.includes(settings.quality) &&
    QUALITY_OPTIONS.some((option) => option.id === settings.quality)
      ? settings.quality
      : config.defaults.quality;

  return {
    providerId: selectedModel?.providerId ?? "",
    model: selectedModel?.id ?? "",
    ratio,
    resolution,
    quality,
    batchSize: normalizeBatchSize(settings.batchSize),
  };
}

export default function App() {
  const [sessions, setSessions] = useState<ChatSession[]>(ensureSessions);
  const [activeSessionId, setActiveSessionId] = useState<string>(() => sessions[0]?.id ?? "");
  const [settings, setSettings] = useState<GenerationSettings>(loadSettings);
  const [view, setView] = useState<View>("create");
  const [config, setConfig] = useState<AppConfig | null>(null);
  const [configLoading, setConfigLoading] = useState(true);
  const [bootError, setBootError] = useState<string | null>(null);
  const [providerDialogOpen, setProviderDialogOpen] = useState(false);
  const [mobileSidebarOpen, setMobileSidebarOpen] = useState(false);
  const [imageCount, setImageCount] = useState(0);
  const [libraryVersion, setLibraryVersion] = useState(0);
  const [toasts, setToasts] = useState<ToastMessage[]>([]);
  const [sessionToDelete, setSessionToDelete] = useState<ChatSession | null>(null);
  const activeSessionTasksRef = useRef<Map<string, number>>(new Map());
  const inFlightItemIdsRef = useRef<Set<string>>(new Set());

  const activeSession = useMemo(
    () => sessions.find((session) => session.id === activeSessionId) ?? sessions[0],
    [sessions, activeSessionId],
  );
  const isGenerating = sessions.some((session) =>
    session.messages.some(
      (message) => message.role === "assistant" && message.status === "generating",
    ),
  );
  const activeSessionGenerating =
    activeSession?.messages.some(
      (message) => message.role === "assistant" && message.status === "generating",
    ) ?? false;

  const notify = useCallback((message: string, tone: ToastTone = "success") => {
    const id = createLocalId();
    setToasts((current) => [...current, { id, message, tone }].slice(-4));
    window.setTimeout(
      () => setToasts((current) => current.filter((toast) => toast.id !== id)),
      tone === "error" ? 5600 : 3200,
    );
  }, []);

  const dismissToast = useCallback((id: string) => {
    setToasts((current) => current.filter((toast) => toast.id !== id));
  }, []);

  const refreshImageCount = useCallback(async () => {
    try {
      const data = await fetchImages({ limit: 1, offset: 0 });
      setImageCount(data.total);
    } catch {
      // The count is decorative; the library surfaces connection errors itself.
    }
  }, []);

  const loadConfig = useCallback(
    async (mode: "boot" | "refresh") => {
      if (mode === "boot") {
        setConfigLoading(true);
        setBootError(null);
      }
      try {
        const data = await fetchConfig();
        setConfig(data);
        setSettings((current) => normalizeSettings(current, data));
        setBootError(null);
      } catch (error) {
        if (mode === "boot") {
          setBootError(errorMessage(error));
        } else {
          notify(errorMessage(error), "error");
        }
      } finally {
        if (mode === "boot") setConfigLoading(false);
      }
    },
    [notify],
  );

  useEffect(() => {
    void loadConfig("boot");
  }, [loadConfig]);

  useEffect(() => {
    saveSessions(sessions);
  }, [sessions]);

  useEffect(() => {
    saveSettings(settings);
  }, [settings]);

  useEffect(() => {
    if (config) void refreshImageCount();
  }, [config, refreshImageCount]);

  useEffect(() => {
    if (sessions.length === 0) {
      const fresh = createSession();
      setSessions([fresh]);
      setActiveSessionId(fresh.id);
      return;
    }
    if (!sessions.some((session) => session.id === activeSessionId)) {
      setActiveSessionId(sessions[0].id);
    }
  }, [sessions, activeSessionId]);

  useEffect(() => {
    const base = view === "library" ? "作品库" : activeSession?.title || "创作台";
    document.title = `${base} · Iris`;
  }, [view, activeSession?.title]);

  const updateAssistantMessage = useCallback(
    (
      sessionId: string,
      messageId: string,
      updater: (message: ChatAssistantMessage) => ChatAssistantMessage,
    ) => {
      const now = new Date().toISOString();
      setSessions((current) =>
        current.map((session) => {
          if (session.id !== sessionId) return session;
          return {
            ...session,
            updatedAt: now,
            messages: session.messages.map((message) =>
              message.role === "assistant" && message.id === messageId
                ? updater(message)
                : message,
            ),
          };
        }),
      );
    },
    [],
  );

  const updateAssistantItem = useCallback(
    (
      sessionId: string,
      messageId: string,
      itemId: string,
      updater: (item: ChatResultItem) => ChatResultItem,
    ) => {
      const now = new Date().toISOString();
      setSessions((current) =>
        current.map((session) => {
          if (session.id !== sessionId) return session;
          const index = session.messages.findIndex(
            (message) => message.role === "assistant" && message.id === messageId,
          );
          if (index < 0) return session;
          const message = session.messages[index];
          if (message.role !== "assistant" || !message.items) return session;
          if (!message.items.some((item) => item.id === itemId)) return session;

          const items = message.items.map((item) =>
            item.id === itemId ? updater(item) : item,
          );
          const messages = [...session.messages];
          messages[index] = {
            ...message,
            items,
            status: aggregateResultStatus(items),
          };
          return { ...session, messages, updatedAt: now };
        }),
      );
    },
    [],
  );

  const performGeneration = useCallback(
    async (sessionId: string, assistantId: string, request: GenerateRequest) => {
      try {
        const { image } = await generateImage(request);
        updateAssistantMessage(sessionId, assistantId, (message) => ({
          ...message,
          status: "done",
          image,
          error: undefined,
        }));
        setLibraryVersion((current) => current + 1);
        void refreshImageCount();
      } catch (error) {
        const message =
          error instanceof ClientApiError ? error.message : errorMessage(error);
        const detail = error instanceof ClientApiError ? error.detail : undefined;
        updateAssistantMessage(sessionId, assistantId, (current) => ({
          ...current,
          status: "error",
          image: undefined,
          error: { message, detail },
        }));
        notify(message, "error");
      }
    },
    [notify, refreshImageCount, updateAssistantMessage],
  );

  const performItemGeneration = useCallback(
    async (
      sessionId: string,
      messageId: string,
      itemId: string,
      request: GenerateRequest,
    ) => {
      try {
        const { image } = await generateImage(request);
        updateAssistantItem(sessionId, messageId, itemId, (item) => ({
          ...item,
          status: "done",
          image,
          error: undefined,
        }));
        setLibraryVersion((current) => current + 1);
        void refreshImageCount();
      } catch (error) {
        const message =
          error instanceof ClientApiError ? error.message : errorMessage(error);
        const detail = error instanceof ClientApiError ? error.detail : undefined;
        updateAssistantItem(sessionId, messageId, itemId, (item) => ({
          ...item,
          status: "error",
          image: undefined,
          error: { message, detail },
        }));
        notify(message, "error");
      }
    },
    [notify, refreshImageCount, updateAssistantItem],
  );

  // Track any in-flight work per session so new submissions stay blocked while
  // individual result retries are allowed to run concurrently.
  const beginSessionTask = (sessionId: string) => {
    const tasks = activeSessionTasksRef.current;
    tasks.set(sessionId, (tasks.get(sessionId) ?? 0) + 1);
  };

  const endSessionTask = (sessionId: string) => {
    const tasks = activeSessionTasksRef.current;
    const next = (tasks.get(sessionId) ?? 1) - 1;
    if (next <= 0) tasks.delete(sessionId);
    else tasks.set(sessionId, next);
  };

  const isSessionBusy = (sessionId: string) =>
    (activeSessionTasksRef.current.get(sessionId) ?? 0) > 0;

  const handleGenerate = (
    prompt: string,
    references: ImageReference[],
    currentSettings: GenerationSettings,
  ) => {
    if (!config) return;
    const sessionId = activeSessionId;
    if (!sessionId) return;
    if (isSessionBusy(sessionId)) return;
    if (!sessions.some((session) => session.id === sessionId)) return;

    if (!currentSettings.providerId || !currentSettings.model) {
      notify("请先配置模型供应商与模型。", "error");
      return;
    }

    const batchSize = normalizeBatchSize(currentSettings.batchSize);
    const now = new Date().toISOString();
    const request: GenerateRequest = {
      prompt,
      providerId: currentSettings.providerId,
      model: currentSettings.model,
      ratio: currentSettings.ratio,
      resolution: currentSettings.resolution,
      quality: currentSettings.quality,
      referenceIds: references.map((reference) => reference.id),
    };
    const providerName = config.models.find(
      (model) => model.providerId === currentSettings.providerId,
    )?.providerName;
    const userMessage: ChatUserMessage = {
      id: createLocalId(),
      role: "user",
      text: prompt,
      references,
      createdAt: now,
    };
    const items: ChatResultItem[] = Array.from(
      { length: batchSize },
      (): ChatResultItem => ({ id: createLocalId(), status: "generating", startedAt: now }),
    );
    const assistantMessage: ChatAssistantMessage = {
      id: createLocalId(),
      role: "assistant",
      status: "generating",
      providerName,
      items,
      request,
      createdAt: now,
    };

    // Claim the session before setState so a rapid double submit cannot start twice.
    beginSessionTask(sessionId);

    setSessions((current) => {
      const target = current.find((session) => session.id === sessionId);
      if (!target) return current;
      const nextTitle =
        target.messages.length === 0 ? titleFromPrompt(prompt) : target.title;
      const updated: ChatSession = {
        ...target,
        title: nextTitle,
        messages: [...target.messages, userMessage, assistantMessage],
        updatedAt: now,
      };
      return [updated, ...current.filter((session) => session.id !== sessionId)];
    });

    void Promise.allSettled(
      items.map((item) =>
        performItemGeneration(sessionId, assistantMessage.id, item.id, request),
      ),
    ).finally(() => {
      endSessionTask(sessionId);
    });
  };

  const resolveRetryRequest = useCallback(
    (base: GenerateRequest): GenerateRequest | null => {
      if (base.providerId) return base;
      const fallback =
        config?.models.find((model) => model.id === base.model) ??
        config?.models.find(
          (model) =>
            model.providerId === settings.providerId && model.id === settings.model,
        ) ??
        config?.models[0];
      if (!fallback) {
        notify("当前没有可用的模型供应商，请先完成供应商配置。", "error");
        return null;
      }
      return { ...base, providerId: fallback.providerId, model: fallback.id };
    },
    [config, notify, settings.model, settings.providerId],
  );

  const handleRetry = (sessionId: string, assistantId: string, itemId?: string) => {
    const session = sessions.find((item) => item.id === sessionId);
    const message = session?.messages.find(
      (item): item is ChatAssistantMessage =>
        item.role === "assistant" && item.id === assistantId,
    );
    if (!message) return;

    if (message.items) {
      // Grouped messages retry one result at a time; retries do not block other
      // failed items, but they keep the composer locked until every retry settles.
      if (!itemId) return;
      const item = message.items.find((entry) => entry.id === itemId);
      if (!item || item.status === "generating") return;
      if (inFlightItemIdsRef.current.has(itemId)) return;

      const request = resolveRetryRequest(message.request);
      if (!request) return;

      inFlightItemIdsRef.current.add(itemId);
      beginSessionTask(sessionId);
      const startedAt = new Date().toISOString();

      updateAssistantItem(sessionId, assistantId, itemId, (current) => ({
        ...current,
        status: "generating",
        startedAt,
        image: undefined,
        error: undefined,
      }));
      void performItemGeneration(sessionId, assistantId, itemId, request).finally(() => {
        inFlightItemIdsRef.current.delete(itemId);
        endSessionTask(sessionId);
      });
      return;
    }

    // Legacy single-image messages do not carry item ids.
    if (itemId) return;
    if (inFlightItemIdsRef.current.has(message.id)) return;

    const request = resolveRetryRequest(message.request);
    if (!request) return;

    inFlightItemIdsRef.current.add(message.id);
    beginSessionTask(sessionId);

    updateAssistantMessage(sessionId, assistantId, (current) => ({
      ...current,
      status: "generating",
      providerName:
        config?.models.find((model) => model.providerId === request.providerId)?.providerName ??
        current.providerName,
      image: undefined,
      error: undefined,
      request,
      createdAt: new Date().toISOString(),
    }));
    void Promise.allSettled([performGeneration(sessionId, assistantId, request)]).finally(
      () => {
        inFlightItemIdsRef.current.delete(message.id);
        endSessionTask(sessionId);
      },
    );
  };

  const handleNewSession = useCallback(() => {
    const fresh = createSession();
    setSessions((current) => [fresh, ...current.filter((session) => session.messages.length > 0)]);
    setActiveSessionId(fresh.id);
    setView("create");
    setMobileSidebarOpen(false);
  }, []);

  const handleRenameSession = useCallback((id: string, title: string) => {
    // Renaming must not bump updatedAt, or history ordering and timestamps would change.
    const nextTitle = Array.from(title.trim()).slice(0, 60).join("");
    if (!nextTitle) return;
    setSessions((current) =>
      current.map((session) =>
        session.id === id && session.title !== nextTitle
          ? { ...session, title: nextTitle }
          : session,
      ),
    );
  }, []);

  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setMobileSidebarOpen(false);
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, []);

  const handleSelectSession = (id: string) => {
    setActiveSessionId(id);
    setView("create");
  };

  const handleConfirmDeleteSession = () => {
    if (!sessionToDelete) return;
    const remaining = sessions.filter((session) => session.id !== sessionToDelete.id);
    if (remaining.length === 0) {
      const fresh = createSession();
      setSessions([fresh]);
      setActiveSessionId(fresh.id);
    } else {
      setSessions(remaining);
      if (activeSessionId === sessionToDelete.id) {
        setActiveSessionId(remaining[0].id);
      }
    }
    setSessionToDelete(null);
  };

  const handleFavoriteImage = useCallback(
    async (image: ImageRecord, favorite: boolean) => {
      await setImageFavorite(image.id, favorite);
      setSessions((current) =>
        current.map((session) => ({
          ...session,
          messages: session.messages.map((message) => {
            if (message.role !== "assistant") return message;
            if (message.items) {
              if (!message.items.some((item) => item.image?.id === image.id)) {
                return message;
              }
              return {
                ...message,
                items: message.items.map((item) =>
                  item.image && item.image.id === image.id
                    ? { ...item, image: { ...item.image, favorite } }
                    : item,
                ),
              };
            }
            if (message.image && message.image.id === image.id) {
              return { ...message, image: { ...message.image, favorite } };
            }
            return message;
          }),
        })),
      );
    },
    [],
  );

  const handleImagesDeleted = useCallback(
    (ids: string[]) => {
      const removed = new Set(ids);
      setSessions((current) =>
        current.map((session) => ({
          ...session,
          messages: session.messages.map((message) => {
            if (message.role !== "assistant") return message;
            if (message.items) {
              if (
                !message.items.some((item) => item.image && removed.has(item.image.id))
              ) {
                return message;
              }
              const items: ChatResultItem[] = message.items.map((item) => {
                if (!item.image || !removed.has(item.image.id)) return item;
                return {
                  ...item,
                  status: "error",
                  image: undefined,
                  error: { message: "这张作品已从作品库删除。" },
                };
              });
              return { ...message, items, status: aggregateResultStatus(items) };
            }
            if (message.image && removed.has(message.image.id)) {
              return {
                ...message,
                status: "error" as const,
                image: undefined,
                error: { message: "这张作品已从作品库删除。" },
              };
            }
            return message;
          }),
        })),
      );
      void refreshImageCount();
    },
    [refreshImageCount],
  );

  if (configLoading && !config) {
    return (
      <div className="boot-screen">
        <BrandMark size={54} />
        <div className="boot-wordmark">iris</div>
        <div className="boot-loader" aria-label="正在启动">
          <span />
          <span />
          <span />
        </div>
      </div>
    );
  }

  if (!config) {
    return (
      <div className="boot-screen boot-error">
        <BrandMark size={54} />
        <span className="eyebrow">CONNECTION ERROR</span>
        <h1>无法连接本地服务</h1>
        <p>{bootError ?? "服务尚未启动，请检查终端中的运行状态。"}</p>
        <button
          type="button"
          className="button button-primary"
          onClick={() => void loadConfig("boot")}
          disabled={configLoading}
        >
          {configLoading ? <RefreshCw size={15} className="spin" /> : <RefreshCw size={15} />}
          重新连接
        </button>
        <small>
          请确认已在项目目录运行 <code>npm run dev</code>
        </small>
      </div>
    );
  }

  return (
    <div className="app-shell">
      <Sidebar
        view={view}
        sessions={sessions}
        activeSessionId={activeSessionId}
        imageCount={imageCount}
        apiConfigured={config.configured}
        mobileOpen={mobileSidebarOpen}
        onCloseMobile={() => setMobileSidebarOpen(false)}
        onNewSession={handleNewSession}
        onSelectSession={handleSelectSession}
        onRenameSession={handleRenameSession}
        onDeleteSession={(id) => {
          const session = sessions.find((item) => item.id === id);
          if (session) setSessionToDelete(session);
        }}
        onNavigate={setView}
        onOpenProviders={() => setProviderDialogOpen(true)}
      />

      <div className="workspace">
        <Topbar
          view={view}
          title={activeSession?.title ?? "新的创作"}
          isGenerating={isGenerating}
          imageCount={imageCount}
          onOpenSidebar={() => setMobileSidebarOpen(true)}
          onOpenLibrary={() => setView("library")}
          onNewSession={handleNewSession}
          onOpenProviders={() => setProviderDialogOpen(true)}
        />

        <div className="workspace-view">
          {view === "create" && activeSession ? (
            <ChatView
              key={activeSession.id}
              session={activeSession}
              config={config}
              settings={settings}
              isGenerating={activeSessionGenerating}
              onSettingsChange={setSettings}
              onGenerate={handleGenerate}
              onRetry={handleRetry}
              onToggleFavorite={handleFavoriteImage}
              onOpenProviders={() => setProviderDialogOpen(true)}
              notify={notify}
            />
          ) : view === "library" ? (
            <LibraryView
              config={config}
              refreshToken={libraryVersion}
              onOpenCreate={() => {
                handleNewSession();
              }}
              onFavoriteImage={handleFavoriteImage}
              onDeleted={handleImagesDeleted}
              notify={notify}
            />
          ) : (
            <div className="workspace-fallback">
              <AlertCircle size={22} />
              <p>正在准备创作台…</p>
            </div>
          )}
        </div>
      </div>

      <ProviderSettingsDialog
        open={providerDialogOpen}
        onClose={() => setProviderDialogOpen(false)}
        onChanged={() => loadConfig("refresh")}
        notify={notify}
      />

      <ConfirmDialog
        open={Boolean(sessionToDelete)}
        title="删除这个创作对话？"
        description="对话记录将从这台设备移除。已经生成的作品仍会保留在作品库中。"
        confirmLabel="删除对话"
        onConfirm={handleConfirmDeleteSession}
        onClose={() => setSessionToDelete(null)}
      />

      <ToastViewport toasts={toasts} onDismiss={dismissToast} />
    </div>
  );
}
