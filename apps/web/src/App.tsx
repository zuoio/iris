import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AlertCircle, RefreshCw } from "lucide-react";
import { QUALITY_OPTIONS, RATIO_OPTIONS, RESOLUTION_OPTIONS } from "../shared/constants";
import type {
  AppConfig,
  SubmitGeneration,
  ImageRecord,
  GalleryDraftPlan,
  ImageReference,
} from "../shared/types";
import {
  fetchConfig,
  fetchImages,
  submitGeneration,
  retryGeneration,
  renameSession,
  deleteSession,
  setImageFavorite,
  ClientApiError,
} from "./api";
import { BrandMark } from "./components/BrandMark";
import { SettingsDialog } from "./components/SettingsDialog";
import { MaterialGallery } from "./components/MaterialGallery";
import { ChatView } from "./components/ChatView";
import { ConfirmDialog } from "./components/ConfirmDialog";
import { LibraryView } from "./components/LibraryView";
import { Sidebar } from "./components/Sidebar";
import { ToastViewport } from "./components/ToastViewport";
import { Topbar } from "./components/Topbar";
import { NEW_DRAFT, draftSnapshot, readDraft, writeDraft } from "./lib/drafts";
import { normalizeBatchSize } from "./lib/batch";
import { useStudio } from "./lib/useStudio";
import { errorMessage } from "./lib/format";
import {
  createLocalId,
  createSession,
  loadSettings,
  saveSettings,
} from "./lib/storage";
import type {
  ChatSession,
  GenerationSettings,
  ToastMessage,
  ToastTone,
  View,
} from "./types";

function normalizeSettings(settings: GenerationSettings, config: AppConfig): GenerationSettings {
  const selectedModel =
    config.models.find(
      (item) => item.providerId === settings.providerId && item.id === settings.model,
    ) ??
    (!settings.providerId ? config.models.find((item) => item.id === settings.model) : undefined) ??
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
  const [draft, setDraft] = useState(createSession);
  const [acceptedId, setAcceptedId] = useState("");
  const [activeSessionId, setActiveSessionId] = useState(draft.id);
  const [settings, setSettings] = useState<GenerationSettings>(loadSettings);
  const [view, setView] = useState<View>("create");
  const [config, setConfig] = useState<AppConfig | null>(null);
  const [configLoading, setConfigLoading] = useState(true);
  const [bootError, setBootError] = useState<string | null>(null);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [creativeRevision, setCreativeRevision] = useState(0);
  const [replacement, setReplacement] = useState<GalleryDraftPlan | null>(null);
  const [draftSeed, setDraftSeed] = useState<{ sessionId: string; content: GalleryDraftPlan } | null>(null);
  const [mobileSidebarOpen, setMobileSidebarOpen] = useState(false);
  const [imageCount, setImageCount] = useState(0);
  const [toasts, setToasts] = useState<ToastMessage[]>([]);
  const [sessionToDelete, setSessionToDelete] = useState<ChatSession | null>(null);
  const inFlightItemIdsRef = useRef(new Set<string>());
  const ambiguousSubmissionsRef = useRef(new Map<string, { payload: string; id: string }>());

  const notify = useCallback((message: string, tone: ToastTone = "success") => {
    const id = createLocalId();
    setToasts((current) => [...current, { id, message, tone }].slice(-4));
    window.setTimeout(
      () => setToasts((current) => current.filter((toast) => toast.id !== id)),
      tone === "error" ? 5600 : 3200,
    );
  }, []);

  const { snapshot, refresh: refreshStudio } = useStudio(notify);
  const sessions = useMemo(() => {
    const saved = snapshot?.sessions ?? [];
    return saved.some((session) => session.id === draft.id) ? saved : [draft, ...saved];
  }, [snapshot, draft]);
  const activeSession = sessions.find((session) => session.id === activeSessionId) ?? sessions[0];

  const owner = activeSession.messages.length || acceptedId === activeSession.id ? activeSession.id : NEW_DRAFT;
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
    saveSettings(settings);
  }, [settings]);

  const libraryRevision = snapshot?.libraryRevision;
  useEffect(() => {
    if (libraryRevision !== undefined) void refreshImageCount();
  }, [libraryRevision, refreshImageCount]);

  useEffect(() => {
    // Once the server owns this session, keep a separate fresh fallback for deletions from other tabs.
    if (snapshot?.sessions.some((session) => session.id === draft.id)) setDraft(createSession());
  }, [draft.id, snapshot]);

  useEffect(() => {
    const base = view === "library" ? "作品库" : view === "gallery" ? "素材图库" : activeSession?.title || "创作台";
    document.title = `${base} · Iris`;
  }, [view, activeSession?.title]);

  const handleGenerate = async (prompt: string, references: ImageReference[], currentSettings: GenerationSettings) => {
    const sessionId = activeSession.id;
    const submitted = draftSnapshot(owner);
    const { providerId, model, ratio, resolution, quality } = currentSettings;
    const input = { prompt, providerId, model, ratio, resolution, quality, sessionId,
      batchSize: normalizeBatchSize(currentSettings.batchSize), referenceIds: references.map((reference) => reference.id) };
    const payload = JSON.stringify(input);
    const pending = ambiguousSubmissionsRef.current.get(sessionId);
    const submissionId = pending?.payload === payload ? pending.id : createLocalId();
    const request: SubmitGeneration = { ...input, submissionId };
    try {
      await submitGeneration(request);
      if (owner === NEW_DRAFT) setAcceptedId(sessionId);
      if (submitted === draftSnapshot(owner) && !writeDraft(owner)) notify("已提交，但无法清除浏览器草稿，请检查存储权限。", "error");
      ambiguousSubmissionsRef.current.delete(sessionId);
      refreshStudio();
      return true;
    } catch (error) {
      if (error instanceof ClientApiError && error.status === 0) {
        ambiguousSubmissionsRef.current.set(sessionId, { payload, id: submissionId });
        notify("无法确认是否提交成功。网络恢复后可用原内容再次提交，不会创建重复任务。", "error");
      } else {
        ambiguousSubmissionsRef.current.delete(sessionId);
        notify(errorMessage(error), "error");
      }
      refreshStudio();
      return false;
    }
  };

  const handleRetry = async (sessionId: string, assistantId: string, itemId = assistantId) => {
    const key = `${sessionId}/${assistantId}/${itemId}`;
    if (inFlightItemIdsRef.current.has(key)) return;
    inFlightItemIdsRef.current.add(key);
    try {
      await retryGeneration(sessionId, assistantId, itemId);
    } catch (error) {
      notify(errorMessage(error), "error");
    } finally {
      inFlightItemIdsRef.current.delete(key);
      refreshStudio();
    }
  };

  const handleNewSession = useCallback(() => {
    setActiveSessionId(draft.id);
    setView("create");
    setMobileSidebarOpen(false);
  }, [draft.id]);

  const handleGalleryDraft = (content: GalleryDraftPlan) => {
    const fresh = createSession();
    setDraftSeed({ sessionId: fresh.id, content });
    setDraft(fresh);
    setActiveSessionId(fresh.id);
    setView("create");
  };
  const clearDraftSeed = useCallback(() => setDraftSeed(null), []);

  const handleRenameSession = useCallback(async (id: string, title: string) => {
    const nextTitle = Array.from(title.trim()).slice(0, 60).join("");
    if (!nextTitle) return;
    try {
      await renameSession(id, nextTitle);
      refreshStudio();
    } catch (error) {
      notify(errorMessage(error), "error");
    }
  }, [notify, refreshStudio]);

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

  const handleConfirmDeleteSession = async () => {
    if (!sessionToDelete) return;
    await deleteSession(sessionToDelete.id);
    if (!writeDraft(sessionToDelete.id)) notify("无法清除本地草稿，请检查浏览器存储权限。", "error");
    if (activeSessionId === sessionToDelete.id) handleNewSession();
    refreshStudio();
  };

  const handleFavoriteImage = useCallback(async (image: ImageRecord, favorite: boolean) => {
    await setImageFavorite(image.id, favorite);
    refreshStudio();
  }, [refreshStudio]);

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
        activeSessionId={activeSession.id}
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
        onOpenProviders={() => setSettingsOpen(true)}
      />

      <div className="workspace">
        <Topbar
          view={view}
          title={activeSession?.title ?? "新的创作"}
          activeJobs={snapshot?.active ?? []}
          onSelectSession={handleSelectSession}
          imageCount={imageCount}
          onOpenSidebar={() => setMobileSidebarOpen(true)}
          onOpenLibrary={() => setView("library")}
          onNewSession={handleNewSession}
          onOpenProviders={() => setSettingsOpen(true)}
        />

        <div className="workspace-view">
          {view === "create" && activeSession ? (
            <ChatView
              key={activeSession.id}
              session={activeSession}
              owner={owner}
              restoreSettings={(saved) => setSettings(normalizeSettings(saved, config))}
              initialDraft={draftSeed?.sessionId === activeSession.id ? draftSeed.content : undefined}
              onInitialDraftApplied={clearDraftSeed}
              config={config}
              settings={settings}
              onSettingsChange={setSettings}
              onGenerate={handleGenerate}
              onRetry={handleRetry}
              onToggleFavorite={handleFavoriteImage}
              onOpenProviders={() => setSettingsOpen(true)}
              notify={notify}
            />
          ) : view === "gallery" ? (
            <MaterialGallery creativeRevision={creativeRevision} onUseDraft={(content) => {
              if (draftSnapshot(NEW_DRAFT)) setReplacement(content);
              else handleGalleryDraft(content);
            }} />
          ) : view === "library" ? (
            <LibraryView
              config={config}
              refreshToken={libraryRevision ?? 0}
              onOpenCreate={() => {
                handleNewSession();
              }}
              onReference={(reference) => {
                const current = readDraft(owner) ?? { prompt: "", attachments: [] };
                if (current.attachments.length >= config.maxReferences) throw new Error("参考图已满，请先移除一张。");
                current.attachments.push({ localId: createLocalId(), reference, previewUrl: reference.url,
                  size: 0, status: "ready", name: reference.originalName ?? "作品" });
                writeDraft(owner, current);
                setView("create");
                notify("已加入当前草稿的参考图。");
              }}
              referenceFull={(readDraft(owner)?.attachments.length ?? 0) >= config.maxReferences}
              onFavoriteImage={handleFavoriteImage}
              onDeleted={refreshStudio}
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

      <ConfirmDialog open={Boolean(replacement)} title="替换新创作草稿？" description="将替换新创作中未发送的提示词和参考图。历史会话的草稿不会改变。"
        confirmLabel="替换草稿" tone="default" onClose={() => setReplacement(null)} onConfirm={() => { if (replacement) handleGalleryDraft(replacement); }} />
      <SettingsDialog
        open={settingsOpen}
        onClose={() => setSettingsOpen(false)}
        onCreativeSaved={() => { setCreativeRevision((value) => value + 1); notify("创作设置已保存"); }}
        onChanged={() => loadConfig("refresh")}
        notify={notify}
      />

      <ConfirmDialog
        open={Boolean(sessionToDelete)}
        title="删除这个创作对话？"
        description="对话记录将被移除。排队和生成中的任务会继续，完成的作品仍保存在作品库中。"
        confirmLabel="删除对话"
        onConfirm={handleConfirmDeleteSession}
        onClose={() => setSessionToDelete(null)}
      />

      <ToastViewport toasts={toasts} onDismiss={dismissToast} />
    </div>
  );
}
