import { useEffect, useEffectEvent, useMemo, useRef, useState, type FormEvent } from "react";
import { createPortal } from "react-dom";
import {
  AlertCircle,
  Check,
  Eye,
  EyeOff,
  FileText,
  ImageIcon,
  List,
  Loader2,
  Monitor,
  Palette,
  Plus,
  Search,
  Server,
  Trash2,
  X,
} from "lucide-react";
import { DEFAULT_PROVIDER_RPM, MAX_PROVIDER_RPM, MAX_PROVIDER_TIMEOUT_SECONDS } from "../../shared/types";
import type {
  ProviderInput,
  ProviderModel,
  ProviderProbeModel,
  ProviderProbeResult,
  ProviderSummary,
} from "../../shared/types";
import {
  ClientApiError,
  createProvider,
  deleteProvider,
  fetchProviders,
  probeProvider,
  updateProvider,
} from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import type { GalleryCardSize } from "../lib/storage";
import type { ToastTone } from "../types";
import { ConfirmDialog } from "./ConfirmDialog";
import { CreativeSettingsEditor, type EditorStatus } from "./CreativeSettingsEditor";
import { WorkspaceTabs } from "./WorkspaceTabs";

const SETTINGS_TABS = [
  { id: "appearance", label: "外观", icon: Monitor },
  { id: "providers", label: "供应商", icon: Server },
  { id: "templates", label: "提示词模板", icon: FileText },
  { id: "styles", label: "画风预设", icon: Palette },
] as const;
type SettingsSection = (typeof SETTINGS_TABS)[number]["id"];

interface AppearanceProps {
  cardSize: GalleryCardSize;
  onCardSizeChange: (size: GalleryCardSize) => void;
}

function AppearanceSettings({ cardSize, onCardSizeChange }: AppearanceProps) {
  return (
    <section className="appearance-settings">
      <h3>素材图库卡片大小</h3>
      <p>调整图库中图片的显示大小，不改变原图。选择后立即生效，仅保存在当前浏览器。</p>
      <div className="appearance-options" role="group" aria-label="素材图库卡片大小">
        {(["standard", "large"] as const).map((size) => (
          <button key={size} type="button" aria-pressed={size === cardSize} onClick={() => onCardSizeChange(size)}>
            <span className="appearance-preview" aria-hidden="true">
              {Array.from({ length: size === "standard" ? 4 : 3 }, (_, index) => <span key={index} />)}
            </span>
            {size === "standard" ? "标准" : "大图"}{size === cardSize && <Check size={16} />}
          </button>
        ))}
      </div>
    </section>
  );
}

interface SettingsDialogProps extends AppearanceProps {
  open: boolean;
  onClose: () => void;
  onChanged: () => Promise<void> | void;
  onCreativeSaved: () => void;
  notify: (message: string, tone?: ToastTone) => void;
}

interface DraftProvider {
  id: string | null;
  name: string;
  baseUrl: string;
  apiKey: string;
  enabled: boolean;
  rpm: string;
  timeoutSeconds: string;
  models: ProviderModel[];
  hasApiKey: boolean;
  keyHint?: string;
}

type PendingAction =
  | { type: "close" }
  | { type: "add" }
  | { type: "section"; section: SettingsSection }
  | { type: "select"; id: string };

interface ProbeFailure {
  message: string;
  detail?: string;
}

function providerFromSummary(provider: ProviderSummary): DraftProvider {
  return {
    id: provider.id,
    name: provider.name,
    baseUrl: provider.baseUrl,
    apiKey: "",
    enabled: provider.enabled,
    rpm: String(provider.rpm),
    timeoutSeconds: String(provider.timeoutSeconds ?? ""),
    models: provider.models.map((model) => ({ ...model })),
    hasApiKey: provider.hasApiKey,
    keyHint: provider.keyHint,
  };
}

function emptyDraft(): DraftProvider {
  return {
    id: null,
    name: "",
    baseUrl: "",
    apiKey: "",
    enabled: true,
    rpm: String(DEFAULT_PROVIDER_RPM),
    timeoutSeconds: "",
    models: [],
    hasApiKey: false,
  };
}

function monogram(name: string): string {
  const trimmed = name.trim();
  return trimmed ? Array.from(trimmed)[0].toUpperCase() : "+";
}

function ProviderAvatar({ name }: { name: string }) {
  return (
    <span className="provider-avatar" aria-hidden="true">
      {monogram(name)}
    </span>
  );
}

function sameModels(a: ProviderModel[], b: ProviderModel[]): boolean {
  if (a.length !== b.length) return false;
  return a.every((model, index) => model.id === b[index]?.id);
}

export function SettingsDialog({
  open,
  cardSize,
  onCardSizeChange,
  onClose,
  onChanged,
  onCreativeSaved,
  notify,
}: SettingsDialogProps) {
  const [vertical, setVertical] = useState(() => window.matchMedia("(min-width: 821px)").matches);
  useEffect(() => {
    const media = window.matchMedia("(min-width: 821px)");
    const update = () => setVertical(media.matches);
    media.addEventListener("change", update);
    return () => media.removeEventListener("change", update);
  }, []);
  const closeRef = useRef<HTMLButtonElement>(null);
  const nestedTriggerRef = useRef<HTMLElement | null>(null);
  const [section, setSection] = useState<SettingsSection>("providers");
  const [creativeStatus, setCreativeStatus] = useState<EditorStatus>({ dirty: false, busy: false });
  const providerListRef = useRef<HTMLDivElement>(null);
  const nameInputRef = useRef<HTMLInputElement>(null);
  const modelInputRef = useRef<HTMLInputElement>(null);
  const discoveryRef = useRef<HTMLDivElement>(null);
  const formScrollRef = useRef<HTMLDivElement>(null);
  const [providers, setProviders] = useState<ProviderSummary[]>([]);
  const [loading, setLoading] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [draft, setDraft] = useState<DraftProvider | null>(null);
  const [isNew, setIsNew] = useState(false);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState<string | null>(null);
  const [showKey, setShowKey] = useState(false);
  const [modelInput, setModelInput] = useState("");
  const [pendingAction, setPendingAction] = useState<PendingAction | null>(null);
  const [deleteTarget, setDeleteTarget] = useState<ProviderSummary | null>(null);
  const [reloadToken, setReloadToken] = useState(0);
  const [probing, setProbing] = useState(false);
  const [probeResult, setProbeResult] = useState<ProviderProbeResult | null>(null);
  const [probeError, setProbeError] = useState<ProbeFailure | null>(null);
  const [probeSource, setProbeSource] = useState<string | null>(null);
  const [discoveryOpen, setDiscoveryOpen] = useState(false);
  const [discoveryFilter, setDiscoveryFilter] = useState<"image" | "all">("image");
  const [discoveryQuery, setDiscoveryQuery] = useState("");
  const [discoverySelected, setDiscoverySelected] = useState<Set<string>>(
    () => new Set(),
  );
  const probeAbortRef = useRef<AbortController | null>(null);
  const probeRequestRef = useRef(0);

  const selectedProvider = providers.find((provider) => provider.id === selectedId) ?? null;
  const configuredModelIds = useMemo(
    () => new Set((draft?.models ?? []).map((model) => model.id)),
    [draft?.models],
  );
  const currentProbeSource = draft
    ? [
        draft.id ?? "new",
        draft.baseUrl.trim(),
        draft.apiKey.trim(),
        draft.hasApiKey ? "saved" : "none",
      ].join("|")
    : "";
  const availableDiscoveredModels = useMemo(() => {
    if (!probeResult) return [];
    const query = discoveryQuery.trim().toLowerCase();
    return probeResult.models.filter((model) => {
      if (discoveryFilter === "image" && !model.imageCapable) return false;
      if (!query) return true;
      return (
        model.id.toLowerCase().includes(query) ||
        (model.ownedBy?.toLowerCase().includes(query) ?? false)
      );
    });
  }, [probeResult, discoveryFilter, discoveryQuery]);
  const selectableDiscoveredModels = availableDiscoveredModels.filter(
    (model) => !configuredModelIds.has(model.id),
  );
  const allVisibleSelected =
    selectableDiscoveredModels.length > 0 &&
    selectableDiscoveredModels.every((model) => discoverySelected.has(model.id));
  const canProbe = Boolean(draft?.baseUrl.trim()) && !saving && !probing;

  const dirty = useMemo(() => {
    if (!draft) return false;
    if (draft.apiKey.trim() || modelInput.trim()) return true;
    if (!draft.id) {
      return Boolean(
        draft.name.trim() || draft.baseUrl.trim() || !draft.enabled || draft.models.length > 0 ||
        draft.rpm !== String(DEFAULT_PROVIDER_RPM) || draft.timeoutSeconds,
      );
    }
    if (!selectedProvider) return true;
    return (
      draft.name !== selectedProvider.name ||
      draft.baseUrl !== selectedProvider.baseUrl ||
      draft.enabled !== selectedProvider.enabled ||
      draft.rpm !== String(selectedProvider.rpm) ||
      draft.timeoutSeconds !== String(selectedProvider.timeoutSeconds ?? "") ||
      !sameModels(draft.models, selectedProvider.models)
    );
  }, [draft, modelInput, selectedProvider]);

  const clearProbeState = () => {
    probeRequestRef.current += 1;
    probeAbortRef.current?.abort();
    probeAbortRef.current = null;
    setProbing(false);
    setProbeResult(null);
    setProbeError(null);
    setProbeSource(null);
    setDiscoveryOpen(false);
    setDiscoveryFilter("image");
    setDiscoveryQuery("");
    setDiscoverySelected(new Set());
  };

  const applySelect = (provider: ProviderSummary) => {
    clearProbeState();
    setSelectedId(provider.id);
    setIsNew(false);
    setDraft(providerFromSummary(provider));
    setFormError(null);
    setShowKey(false);
    setModelInput("");
  };

  const startNew = () => {
    clearProbeState();
    setSelectedId(null);
    setIsNew(true);
    setDraft(emptyDraft());
    setFormError(null);
    setShowKey(false);
    setModelInput("");
    window.setTimeout(() => nameInputRef.current?.focus(), 40);
  };

  const runProbe = async (openModels: boolean) => {
    if (!draft || saving || probing) return;
    const baseUrl = draft.baseUrl.trim();
    if (!baseUrl) {
      setProbeError({ message: "请先填写 Base URL。" });
      setProbeResult(null);
      setDiscoveryOpen(false);
      return;
    }

    if (probeResult && probeSource === currentProbeSource) {
      if (openModels) {
        setDiscoveryOpen(true);
        setDiscoveryFilter(probeResult.imageModelCount > 0 ? "image" : "all");
        setDiscoveryQuery("");
        setDiscoverySelected(new Set());
      }
      return;
    }

    probeRequestRef.current += 1;
    const requestId = probeRequestRef.current;
    probeAbortRef.current?.abort();
    const controller = new AbortController();
    probeAbortRef.current = controller;
    setProbing(true);
    setProbeError(null);
    setProbeResult(null);
    setProbeSource(null);
    setDiscoveryOpen(false);

    try {
      const result = await probeProvider(
        {
          ...(draft.id ? { providerId: draft.id } : {}),
          baseUrl,
          ...(draft.apiKey.trim() ? { apiKey: draft.apiKey.trim() } : {}),
        },
        controller.signal,
      );
      if (probeRequestRef.current !== requestId) return;
      setProbeResult(result);
      setProbeSource(currentProbeSource);
      if (openModels) {
        setDiscoveryOpen(true);
        setDiscoveryFilter(result.imageModelCount > 0 ? "image" : "all");
        setDiscoveryQuery("");
        setDiscoverySelected(new Set());
      }
    } catch (reason) {
      if (probeRequestRef.current !== requestId || isAbortError(reason)) return;
      setProbeResult(null);
      setProbeSource(null);
      setDiscoveryOpen(false);
      setProbeError(
        reason instanceof ClientApiError
          ? { message: reason.message, detail: reason.detail }
          : { message: errorMessage(reason) },
      );
    } finally {
      if (probeRequestRef.current === requestId) {
        setProbing(false);
        probeAbortRef.current = null;
      }
    }
  };

  const toggleDiscovered = (model: ProviderProbeModel) => {
    if (configuredModelIds.has(model.id)) return;
    setDiscoverySelected((current) => {
      const next = new Set(current);
      if (next.has(model.id)) next.delete(model.id);
      else next.add(model.id);
      return next;
    });
  };

  const toggleSelectAllVisible = () => {
    setDiscoverySelected((current) => {
      const next = new Set(current);
      if (allVisibleSelected) {
        for (const model of selectableDiscoveredModels) next.delete(model.id);
      } else {
        for (const model of selectableDiscoveredModels) next.add(model.id);
      }
      return next;
    });
  };

  const addSelectedDiscoveredModels = () => {
    if (!draft || !probeResult || discoverySelected.size === 0) return;
    const modelsToAdd = probeResult.models.filter(
      (model) => discoverySelected.has(model.id) && !configuredModelIds.has(model.id),
    );
    if (modelsToAdd.length === 0) return;
    const remaining = 30 - draft.models.length;
    if (modelsToAdd.length > remaining) {
      setFormError(
        remaining > 0
          ? `最多还能添加 ${remaining} 个模型，请减少选择。`
          : "每个供应商最多添加 30 个模型。",
      );
      return;
    }
    setDraft({
      ...draft,
      models: [...draft.models, ...modelsToAdd.map((model) => ({ id: model.id }))],
    });
    setDiscoverySelected(new Set());
    setFormError(null);
    notify(`已添加 ${modelsToAdd.length} 个模型，保存后生效`, "success");
  };

  const handleFetchModels = () => {
    if (discoveryOpen) {
      setDiscoveryOpen(false);
      return;
    }
    void runProbe(true);
  };

  const applyPendingAction = (action: PendingAction) => {
    if (action.type === "close") {
      onClose();
      return;
    }
    if (action.type === "section") {
      if (section === "providers" && dirty) {
        const provider = selectedProvider ?? providers[0];
        if (provider) applySelect(provider);
        else { setSelectedId(null); setDraft(null); setIsNew(false); setFormError(null); setModelInput(""); }
      }
      if (section === "providers") clearProbeState();
      setCreativeStatus({ dirty: false, busy: false });
      setSection(action.section);
      return;
    }
    if (action.type === "add") {
      startNew();
      return;
    }
    const provider = providers.find((item) => item.id === action.id);
    if (provider) applySelect(provider);
  };

  const attemptAction = (action: PendingAction) => {
    if (saving || creativeStatus.busy) return;
    if (section === "providers" ? dirty : creativeStatus.dirty) {
      nestedTriggerRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : closeRef.current;
      setPendingAction(action);
      return;
    }
    applyPendingAction(action);
  };

  useEffect(() => {
    clearProbeState();
    if (!open) {
      setSection("providers");
      setCreativeStatus({ dirty: false, busy: false });
      setLoading(false);
      setLoadError(null);
      setPendingAction(null);
      setDeleteTarget(null);
      return;
    }

    let cancelled = false;
    setLoading(true);
    setLoadError(null);
    fetchProviders()
      .then((data) => {
        if (cancelled) return;
        setProviders(data.providers);
        const first = data.providers[0] ?? null;
        setSelectedId(first?.id ?? null);
        setDraft(first ? providerFromSummary(first) : null);
        setIsNew(false);
        setFormError(null);
        setShowKey(false);
        setModelInput("");
      })
      .catch((reason) => {
        if (!cancelled) setLoadError(errorMessage(reason));
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });

    return () => {
      cancelled = true;
    };
  }, [open, reloadToken]);

  useEffect(() => {
    return () => {
      probeRequestRef.current += 1;
      probeAbortRef.current?.abort();
    };
  }, []);

  useEffect(() => {
    if (!open || !discoveryOpen) return;
    const timer = window.setTimeout(() => {
      const scroller = formScrollRef.current;
      const panel = discoveryRef.current;
      if (!scroller || !panel) return;
      const offset =
        panel.getBoundingClientRect().top - scroller.getBoundingClientRect().top;
      scroller.scrollTo({
        top: Math.max(0, scroller.scrollTop + offset - 8),
        behavior: "smooth",
      });
    }, 60);
    return () => window.clearTimeout(timer);
  }, [open, discoveryOpen]);

  useEffect(() => {
    if (!open || loading || section !== "providers") return;
    providerListRef.current?.querySelector(".is-active")?.scrollIntoView({ block: "nearest", inline: "nearest" });
  }, [open, loading, section, selectedId, isNew]);

  const handleEscape = useEffectEvent((event: KeyboardEvent) => {
    if (event.key !== "Escape" || pendingAction || deleteTarget) return;
    attemptAction({ type: "close" });
  });

  useEffect(() => {
    if (!open) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const previousFocus = document.activeElement;
    closeRef.current?.focus();

    // Escape reads the latest draft without resetting focus on edits.
    const handleKeyDown = (event: KeyboardEvent) => handleEscape(event);
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
      if (previousFocus instanceof HTMLElement && previousFocus.isConnected) previousFocus.focus();
    };
  }, [open]);

  if (!open) return null;

  const handleCloseRequest = () => attemptAction({ type: "close" });
  const restoreNestedFocus = () => {
    const trigger = nestedTriggerRef.current;
    nestedTriggerRef.current = null;
    window.requestAnimationFrame(() => {
      if (trigger?.isConnected && !trigger.closest("[inert]")) trigger.focus();
    });
  };

  const handleSelect = (provider: ProviderSummary) => {
    if (provider.id === selectedId) return;
    attemptAction({ type: "select", id: provider.id });
  };

  const handleAddProvider = () => {
    if (providers.length >= 20 && !isNew) return;
    attemptAction({ type: "add" });
  };

  const addModel = (): boolean => {
    if (!draft) return false;
    const id = modelInput.trim();
    if (!id) return false;
    if (draft.models.some((model) => model.id === id)) {
      notify("该模型已经在列表中。", "error");
      return false;
    }
    if (draft.models.length >= 30) {
      notify("每个供应商最多添加 30 个模型。", "error");
      return false;
    }
    setDraft({ ...draft, models: [...draft.models, { id }] });
    setDiscoverySelected((current) => {
      if (!current.has(id)) return current;
      const next = new Set(current);
      next.delete(id);
      return next;
    });
    setModelInput("");
    setFormError(null);
    window.setTimeout(() => modelInputRef.current?.focus(), 20);
    return true;
  };

  const removeModel = (id: string) => {
    if (!draft) return;
    setDraft({ ...draft, models: draft.models.filter((model) => model.id !== id) });
  };

  const resetDraft = () => {
    if (isNew) {
      const fallback = providers[0] ?? null;
      if (fallback) applySelect(fallback);
      else {
        setDraft(null);
        setIsNew(false);
        setSelectedId(null);
      }
      setFormError(null);
      return;
    }
    if (selectedProvider) applySelect(selectedProvider);
  };

  const handleSave = async (event: FormEvent) => {
    event.preventDefault();
    if (!draft || saving) return;
    const pendingModel = modelInput.trim();
    let models = draft.models;
    if (pendingModel) {
      if (models.some((model) => model.id === pendingModel)) {
        setFormError("该模型已经在列表中。");
        return;
      }
      models = [...models, { id: pendingModel }];
    }

    if (!draft.name.trim()) {
      setFormError("请填写供应商名称。");
      nameInputRef.current?.focus();
      return;
    }
    if (!draft.baseUrl.trim()) {
      setFormError("请填写 Base URL。");
      return;
    }
    if (models.length === 0) {
      setFormError("请至少添加一个图像模型。");
      modelInputRef.current?.focus();
      return;
    }

    const rpm = Number(draft.rpm);
    if (!Number.isInteger(rpm) || rpm < 1 || rpm > MAX_PROVIDER_RPM) {
      setFormError(`每分钟请求数须为 1–${MAX_PROVIDER_RPM} 的整数。`);
      return;
    }
    const timeoutSeconds = draft.timeoutSeconds.trim() ? Number(draft.timeoutSeconds) : null;
    if (timeoutSeconds !== null && (!Number.isInteger(timeoutSeconds) || timeoutSeconds < 1 || timeoutSeconds > MAX_PROVIDER_TIMEOUT_SECONDS)) {
      setFormError(`超时时间须为 1–${MAX_PROVIDER_TIMEOUT_SECONDS} 秒的整数，或留空使用全局设置。`);
      return;
    }
    const input: ProviderInput = {
      name: draft.name.trim(),
      baseUrl: draft.baseUrl.trim(),
      apiFormat: "openai-images",
      enabled: draft.enabled,
      rpm,
      timeoutSeconds,
      models,
    };
    if (draft.apiKey.trim()) input.apiKey = draft.apiKey.trim();

    setSaving(true);
    setFormError(null);
    try {
      const response = draft.id
        ? await updateProvider(draft.id, input)
        : await createProvider(input);
      const saved = response.provider;
      setProviders((current) => {
        const index = current.findIndex((provider) => provider.id === saved.id);
        if (index < 0) return [...current, saved];
        const next = [...current];
        next[index] = saved;
        return next;
      });
      setSelectedId(saved.id);
      setIsNew(false);
      setDraft(providerFromSummary(saved));
      setModelInput("");
      setShowKey(false);
      clearProbeState();
      notify(draft.id ? "供应商配置已保存" : "供应商已添加", "success");
      await onChanged();
    } catch (reason) {
      setFormError(errorMessage(reason));
      notify(errorMessage(reason), "error");
    } finally {
      setSaving(false);
    }
  };

  const confirmDelete = async () => {
    if (!deleteTarget) return;
    await deleteProvider(deleteTarget.id);
    const remaining = providers.filter((provider) => provider.id !== deleteTarget.id);
    setProviders(remaining);
    const next = remaining[0] ?? null;
    if (next) applySelect(next);
    else {
      setSelectedId(null);
      setDraft(null);
      setIsNew(false);
    }
    setDeleteTarget(null);
    notify("供应商已删除", "success");
    await onChanged();
  };

  const retryLoad = () => setReloadToken((current) => current + 1);

  const showRail = !loading && !loadError && (providers.length > 0 || isNew);

  return createPortal(
    <>
      <div
        className="provider-layer"
        onMouseDown={(event) => {
          if (event.target === event.currentTarget) handleCloseRequest();
        }}
      >
        <div
          className="provider-dialog"
          role="dialog"
          aria-modal="true"
          aria-labelledby="provider-settings-title"
          inert={Boolean(pendingAction || deleteTarget)}
          onKeyDown={(event) => {
            if (event.key !== "Tab") return;
            const items = Array.from(event.currentTarget.querySelectorAll<HTMLElement>(
              'button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), summary, a[href]',
            )).filter((item) => item.tabIndex >= 0 && item.getClientRects().length);
            const first = items[0], last = items.at(-1);
            if (event.shiftKey && (document.activeElement === first || document.activeElement?.closest(".settings-directory")) && last) { event.preventDefault(); last.focus(); }
            if (!event.shiftKey && document.activeElement === last && first) { event.preventDefault(); first.focus(); }
          }}
        >
          <aside className="settings-directory">
            <h2 id="provider-settings-title">设置</h2>
            <WorkspaceTabs id="settings-tabs" label="设置类别" choices={SETTINGS_TABS} active={section} vertical={vertical}
              onSelect={(next) => { if (next !== section) attemptAction({ type: "section", section: next }); }} />
          </aside>
          <div className="settings-tabpanel" role="tabpanel" id="settings-tabs-panel" aria-labelledby={`settings-tabs-${section}`}>
            <header className="provider-topbar">
              <h2>{SETTINGS_TABS.find((tab) => tab.id === section)?.label}</h2>
              <button ref={closeRef} type="button" className="provider-close" onClick={handleCloseRequest} aria-label="关闭设置">
                <X size={19} />
              </button>
            </header>
            {section === "appearance" && <AppearanceSettings cardSize={cardSize} onCardSizeChange={onCardSizeChange} />}
            {(section === "templates" || section === "styles") && (
              <CreativeSettingsEditor key={section} section={section} onStatus={setCreativeStatus} onSaved={onCreativeSaved} />
            )}
            {section === "providers" && <div className="provider-body">
            {showRail && (
              <aside className="provider-rail" aria-label="供应商列表">
                <div className="provider-list" ref={providerListRef}>
                  {isNew && draft && (
                    <div className="provider-list-item is-active is-draft">
                      <ProviderAvatar name={draft.name} />
                      <span className="provider-list-name">{draft.name.trim() || "新供应商"}</span>
                      <span className="provider-status-dot is-draft" title="尚未保存" />
                    </div>
                  )}
                  {providers.map((provider) => {
                    const selected = selectedId === provider.id && !isNew;
                    return (
                      <button
                        key={provider.id}
                        type="button"
                        className={`provider-list-item${selected ? " is-active" : ""}`}
                        aria-current={selected ? "true" : undefined}
                        onClick={() => handleSelect(provider)}
                      >
                        <ProviderAvatar name={provider.name} />
                        <span className="provider-list-name">{provider.name}</span>
                        <span
                          className={`provider-status-dot ${provider.enabled ? "is-online" : "is-paused"}`}
                          title={provider.enabled ? "已启用" : "已停用"}
                        />
                      </button>
                    );
                  })}
                </div>
                <button type="button" className="button button-secondary provider-add-button" onClick={handleAddProvider}
                  disabled={saving || isNew || providers.length >= 20}>
                  <Plus size={15} />添加供应商
                </button>
              </aside>
            )}

            <section className="provider-main">
              {loading ? (
                <div className="provider-loading">
                  <Loader2 size={23} className="spin" />
                  <span>正在读取供应商配置…</span>
                </div>
              ) : loadError ? (
                <div className="provider-loading is-error">
                  <AlertCircle size={23} />
                  <strong>供应商配置读取失败</strong>
                  <p>{loadError}</p>
                  <button type="button" className="button button-secondary" onClick={retryLoad}>
                    重新加载
                  </button>
                </div>
              ) : !draft ? (
                <div className="provider-empty">
                  <span className="provider-empty-icon">
                    <Server size={24} strokeWidth={1.7} />
                  </span>
                  <h3>还没有模型供应商</h3>
                  <button type="button" className="button button-primary" onClick={handleAddProvider}>
                    <Plus size={15} />
                    添加第一个供应商
                  </button>
                </div>
              ) : (
                <form className="provider-form" onSubmit={(event) => void handleSave(event)}>
                  <div className="provider-form-scroll" ref={formScrollRef}>
                  {formError && (
                    <div className="provider-form-error" role="alert">
                      <AlertCircle size={15} />
                      {formError}
                    </div>
                  )}

                  <div className="provider-form-section">
                    <div className="provider-section-title"><h3>连接设置</h3></div>
                    <div className="provider-name-row">
                      <label className="provider-field">
                        <span className="provider-field-label">供应商名称</span>
                        <input
                          ref={nameInputRef}
                          className="provider-input"
                          value={draft.name}
                          onChange={(event) => setDraft({ ...draft, name: event.target.value })}
                          placeholder="例如 OpenAI"
                          maxLength={60}
                          disabled={saving}
                        />
                      </label>
                      <div className="provider-switch">
                        <span>{draft.enabled ? "已启用" : "已停用"}</span>
                        <button
                          type="button"
                          role="switch"
                          aria-checked={draft.enabled}
                          aria-label="启用该供应商"
                          className={`switch ${draft.enabled ? "is-on" : ""}`}
                          onClick={() => setDraft({ ...draft, enabled: !draft.enabled })}
                          disabled={saving}
                        >
                          <span />
                        </button>
                      </div>
                    </div>

                    <div className="provider-endpoint-row">
                      <label className="provider-field">
                        <span className="provider-field-label">Base URL</span>
                        <input
                          className="provider-input"
                          value={draft.baseUrl}
                          onChange={(event) => {
                            setDraft({ ...draft, baseUrl: event.target.value });
                            clearProbeState();
                          }}
                          placeholder="https://api.openai.com/v1"
                          spellCheck={false}
                          autoComplete="off"
                          disabled={saving || probing}
                        />
                      </label>
                      <div className="provider-field">
                        <span className="provider-field-label">API 格式</span>
                        <span className="provider-api-format">OpenAI Images</span>
                      </div>
                      <button
                        type="button"
                        className="button button-secondary provider-tool-button provider-probe-button"
                        onClick={() => void runProbe(false)}
                        disabled={!canProbe}
                        title={!draft.baseUrl.trim() ? "请先填写 Base URL" : undefined}
                      >
                        {probing ? "测试中…" : probeResult || probeError ? "重新测试" : "测试连接"}
                      </button>
                    </div>

                    <div className="provider-field">
                      <label className="provider-field-label" htmlFor="provider-api-key">API Key</label>
                      <div className="provider-input-wrap">
                        <input
                          id="provider-api-key"
                          className="provider-input has-action"
                          type={showKey ? "text" : "password"}
                          value={draft.apiKey}
                          onChange={(event) => {
                            setDraft({ ...draft, apiKey: event.target.value });
                            clearProbeState();
                          }}
                          placeholder={draft.hasApiKey ? `${draft.keyHint ?? "••••••••"}，留空保留` : "粘贴 API Key"}
                          spellCheck={false}
                          autoComplete="new-password"
                          disabled={saving || probing}
                        />
                        <button
                          type="button"
                          className="provider-input-action"
                          onClick={() => setShowKey((current) => !current)}
                          aria-label={showKey ? "隐藏 API Key" : "显示 API Key"}
                          title={showKey ? "隐藏 API Key" : "显示 API Key"}
                        >
                          {showKey ? <EyeOff size={16} /> : <Eye size={16} />}
                        </button>
                      </div>
                    </div>

                    {(probeResult || probeError) && (
                      <div className="provider-probe">
                        {probeResult && (
                          <span className="provider-probe-status is-success" role="status">
                            <Check size={12} />
                            连接正常 · {probeResult.latencyMs} ms · {probeResult.models.length}
                            {probeResult.truncated ? "+" : ""} 个模型
                          </span>
                        )}
                        {probeError && (
                          <div role="alert">
                            <span className="provider-probe-status is-error">
                              <AlertCircle size={12} />
                              {probeError.message}
                            </span>
                            {probeError.detail && <p className="provider-probe-detail">{probeError.detail}</p>}
                          </div>
                        )}
                      </div>
                    )}
                  </div>

                  <div className="provider-form-section">
                    <div className="provider-section-title">
                      <h3>模型列表 <span className="provider-model-counter">{draft.models.length}/30</span></h3>
                      <button
                        type="button"
                        className={`button button-secondary provider-tool-button ${discoveryOpen ? "is-open" : ""}`}
                        aria-expanded={discoveryOpen}
                        onClick={handleFetchModels}
                        disabled={!canProbe}
                        title={
                          !draft.baseUrl.trim()
                            ? "请先填写 Base URL"
                            : "从供应商获取可用模型"
                        }
                      >
                        {probing ? (
                          <Loader2 size={13} className="spin" />
                        ) : (
                          <List size={13} />
                        )}
                        {discoveryOpen ? "收起" : "获取模型"}
                      </button>
                    </div>

                    {discoveryOpen && probeResult && (
                      <div className="provider-discovery" ref={discoveryRef}>
                        <div className="provider-discovery-head">
                          <div>
                            <strong>可用模型</strong>
                            {probeResult.imageModelCount === 0 && <span>未发现标记为图像的模型</span>}
                          </div>
                          <button
                            type="button"
                            className="provider-discovery-close"
                            onClick={() => setDiscoveryOpen(false)}
                            aria-label="关闭模型列表"
                            title="关闭模型列表"
                          >
                            <X size={15} />
                          </button>
                        </div>

                        <div className="provider-discovery-controls">
                          {probeResult.imageModelCount > 0 && (
                            <div className="provider-discovery-tabs">
                              <button
                                type="button"
                                className={discoveryFilter === "image" ? "is-active" : ""}
                                onClick={() => setDiscoveryFilter("image")}
                                aria-pressed={discoveryFilter === "image"}
                              >
                                图像 {probeResult.imageModelCount}
                              </button>
                              <button
                                type="button"
                                className={discoveryFilter === "all" ? "is-active" : ""}
                                onClick={() => setDiscoveryFilter("all")}
                                aria-pressed={discoveryFilter === "all"}
                              >
                                全部 {probeResult.models.length}
                                {probeResult.truncated ? "+" : ""}
                              </button>
                            </div>
                          )}
                          <label className="provider-discovery-search">
                            <Search size={14} aria-hidden="true" />
                            <input
                              type="search"
                              value={discoveryQuery}
                              onChange={(event) => setDiscoveryQuery(event.target.value)}
                              placeholder="搜索模型 ID 或渠道"
                              aria-label="搜索可用模型"
                            />
                            {discoveryQuery && (
                              <button
                                type="button"
                                onClick={() => setDiscoveryQuery("")}
                                aria-label="清空模型搜索"
                                title="清空"
                              >
                                <X size={12} />
                              </button>
                            )}
                          </label>
                        </div>

                        <div className="provider-discovery-list">
                          {availableDiscoveredModels.length === 0 ? (
                            <div className="provider-discovery-empty">
                              <ImageIcon size={17} />
                              <span>
                                {probeResult.models.length === 0
                                  ? "供应商没有返回可用模型，请检查 API Key 权限。"
                                  : "没有匹配的模型。"}
                              </span>
                            </div>
                          ) : (
                            availableDiscoveredModels.map((model) => {
                              const added = configuredModelIds.has(model.id);
                              const checked = added || discoverySelected.has(model.id);
                              return (
                                <label
                                  className={`provider-discovery-row ${added ? "is-added" : ""}`}
                                  key={model.id}
                                >
                                  <input
                                    type="checkbox"
                                    checked={checked}
                                    disabled={added}
                                    onChange={() => toggleDiscovered(model)}
                                  />
                                  <span className="provider-discovery-copy">
                                    <strong>{model.id}</strong>
                                    {model.ownedBy && <small>{model.ownedBy}</small>}
                                  </span>
                                  {model.imageCapable && (
                                    <span className="provider-model-tag">图像</span>
                                  )}
                                  {added && (
                                    <span className="provider-discovery-added">已添加</span>
                                  )}
                                </label>
                              );
                            })
                          )}
                        </div>

                        <div className="provider-discovery-footer">
                          <button
                            type="button"
                            className="provider-discovery-selectall"
                            onClick={toggleSelectAllVisible}
                            disabled={selectableDiscoveredModels.length === 0}
                          >
                            {allVisibleSelected ? "取消全选" : "全选当前"}
                          </button>
                          <button
                            type="button"
                            className="button button-primary provider-discovery-add"
                            onClick={addSelectedDiscoveredModels}
                            disabled={discoverySelected.size === 0}
                          >
                            <Plus size={13} />
                            添加所选
                            {discoverySelected.size > 0
                              ? ` (${discoverySelected.size})`
                              : ""}
                          </button>
                        </div>
                      </div>
                    )}

                    <div className="provider-model-add">
                      <input
                        ref={modelInputRef}
                        className="provider-input"
                        aria-label="模型 ID"
                        value={modelInput}
                        onChange={(event) => setModelInput(event.target.value)}
                        onKeyDown={(event) => {
                          if (event.key === "Enter") {
                            event.preventDefault();
                            addModel();
                          }
                        }}
                        placeholder="输入模型 ID"
                        spellCheck={false}
                        disabled={saving}
                      />
                      <button
                        type="button"
                        className="button button-secondary"
                        onClick={addModel}
                        disabled={saving || !modelInput.trim()}
                      >
                        <Plus size={14} />
                        添加模型
                      </button>
                    </div>

                    <div className="provider-models">
                      {draft.models.length === 0 ? (
                        <div className="provider-model-empty">
                          <span>至少添加一个模型后才能保存。</span>
                        </div>
                      ) : (
                        draft.models.map((model) => (
                          <div className="provider-model-row" key={model.id}>
                            <span className="provider-model-copy">
                              <strong>{model.id}</strong>
                              {model.label && <small>{model.label}</small>}
                            </span>
                            <button
                              type="button"
                              className="provider-model-remove"
                              onClick={() => removeModel(model.id)}
                              aria-label={`移除模型 ${model.id}`}
                              title="移除模型"
                              disabled={saving}
                            >
                              <Trash2 size={14} />
                            </button>
                          </div>
                        ))
                      )}
                    </div>
                  </div>

                  <div className="provider-form-section">
                    <div className="provider-section-title"><h3>高级设置</h3></div>
                    <div className="provider-advanced-row">
                      <label className="provider-field">
                        <span className="provider-field-label">生图超时（秒）</span>
                        <input
                          className="provider-input"
                          type="number"
                          inputMode="numeric"
                          min={1}
                          max={MAX_PROVIDER_TIMEOUT_SECONDS}
                          step={1}
                          placeholder="留空使用全局设置"
                          value={draft.timeoutSeconds}
                          disabled={saving}
                          onChange={(event) => setDraft({ ...draft, timeoutSeconds: event.target.value })}
                        />
                      </label>
                      <label className="provider-field">
                        <span className="provider-field-label">请求上限（RPM）</span>
                        <input
                          className="provider-input"
                          type="number"
                          inputMode="numeric"
                          min={1}
                          max={MAX_PROVIDER_RPM}
                          step={1}
                          value={draft.rpm}
                          disabled={saving}
                          onChange={(event) => setDraft({ ...draft, rpm: event.target.value })}
                        />
                      </label>
                    </div>
                  </div>
                  </div>

                  <div className="provider-form-footer">
                    {!isNew && selectedProvider && (
                      <button
                        type="button"
                        className="provider-delete-button"
                        onClick={() => setDeleteTarget(selectedProvider)}
                        disabled={saving}
                      >
                        <Trash2 size={14} />
                        删除供应商
                      </button>
                    )}
                    <div className="provider-save-area">
                      {isNew && (
                        <button
                          type="button"
                          className="button button-secondary"
                          onClick={resetDraft}
                          disabled={saving}
                        >
                          取消
                        </button>
                      )}
                      {!isNew && dirty && (
                        <button
                          type="button"
                          className="button button-secondary"
                          onClick={resetDraft}
                          disabled={saving}
                        >
                          撤销修改
                        </button>
                      )}
                      <button
                        type="submit"
                        className="button button-primary"
                        disabled={saving || !dirty}
                      >
                        {saving && <Loader2 size={15} className="spin" />}
                        {isNew ? "保存供应商" : "保存更改"}
                      </button>
                    </div>
                  </div>
                </form>
              )}
            </section>
            </div>}
          </div>
        </div>
      </div>

      <ConfirmDialog
        open={Boolean(pendingAction)}
        title="放弃未保存的修改？"
        description="当前设置还有未保存的内容，切换或关闭后这些修改会丢失。"
        confirmLabel="放弃修改"
        cancelLabel="继续编辑"
        onConfirm={() => {
          if (pendingAction) applyPendingAction(pendingAction);
          setPendingAction(null);
        }}
        onClose={() => { setPendingAction(null); restoreNestedFocus(); }}
      />

      <ConfirmDialog
        open={Boolean(deleteTarget)}
        title={`删除「${deleteTarget?.name ?? ""}」？`}
        description="该供应商的配置与本地保存的 API Key 将被移除。已生成的作品不会被删除。"
        confirmLabel="删除供应商"
        onConfirm={confirmDelete}
        onClose={() => setDeleteTarget(null)}
      />
    </>,
    document.body,
  );
}
