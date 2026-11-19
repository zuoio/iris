import { useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { createPortal } from "react-dom";
import {
  AlertCircle,
  Check,
  Eye,
  EyeOff,
  ImageIcon,
  KeyRound,
  Layers,
  Loader2,
  Plus,
  Save,
  Server,
  Trash2,
  X,
} from "lucide-react";
import type { ProviderInput, ProviderModel, ProviderSummary } from "../../shared/types";
import { createProvider, deleteProvider, fetchProviders, updateProvider } from "../api";
import { errorMessage } from "../lib/format";
import type { ToastTone } from "../types";
import { ConfirmDialog } from "./ConfirmDialog";

interface ProviderSettingsDialogProps {
  open: boolean;
  onClose: () => void;
  onChanged: () => Promise<void> | void;
  notify: (message: string, tone?: ToastTone) => void;
}

interface DraftProvider {
  id: string | null;
  name: string;
  baseUrl: string;
  apiKey: string;
  enabled: boolean;
  models: ProviderModel[];
  hasApiKey: boolean;
  keyHint?: string;
}

type PendingAction =
  | { type: "close" }
  | { type: "add" }
  | { type: "select"; id: string };

function providerFromSummary(provider: ProviderSummary): DraftProvider {
  return {
    id: provider.id,
    name: provider.name,
    baseUrl: provider.baseUrl,
    apiKey: "",
    enabled: provider.enabled,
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
    models: [],
    hasApiKey: false,
  };
}

function monogram(name: string): string {
  const trimmed = name.trim();
  return trimmed ? Array.from(trimmed)[0].toUpperCase() : "+";
}

function ProviderAvatar({ name, large = false }: { name: string; large?: boolean }) {
  return (
    <span className={`provider-avatar ${large ? "is-large" : ""}`} aria-hidden="true">
      {monogram(name)}
    </span>
  );
}

function sameModels(a: ProviderModel[], b: ProviderModel[]): boolean {
  if (a.length !== b.length) return false;
  return a.every((model, index) => model.id === b[index]?.id);
}

export function ProviderSettingsDialog({
  open,
  onClose,
  onChanged,
  notify,
}: ProviderSettingsDialogProps) {
  const closeRef = useRef<HTMLButtonElement>(null);
  const nameInputRef = useRef<HTMLInputElement>(null);
  const modelInputRef = useRef<HTMLInputElement>(null);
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

  const selectedProvider = providers.find((provider) => provider.id === selectedId) ?? null;

  const dirty = useMemo(() => {
    if (!draft) return false;
    if (draft.apiKey.trim() || modelInput.trim()) return true;
    if (!draft.id) {
      return Boolean(draft.name.trim() || draft.baseUrl.trim() || draft.models.length > 0);
    }
    if (!selectedProvider) return true;
    return (
      draft.name !== selectedProvider.name ||
      draft.baseUrl !== selectedProvider.baseUrl ||
      draft.enabled !== selectedProvider.enabled ||
      !sameModels(draft.models, selectedProvider.models)
    );
  }, [draft, modelInput, selectedProvider]);

  const applySelect = (provider: ProviderSummary) => {
    setSelectedId(provider.id);
    setIsNew(false);
    setDraft(providerFromSummary(provider));
    setFormError(null);
    setShowKey(false);
    setModelInput("");
  };

  const startNew = () => {
    setSelectedId(null);
    setIsNew(true);
    setDraft(emptyDraft());
    setFormError(null);
    setShowKey(false);
    setModelInput("");
    window.setTimeout(() => nameInputRef.current?.focus(), 40);
  };

  const applyPendingAction = (action: PendingAction) => {
    if (action.type === "close") {
      onClose();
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
    if (saving) return;
    if (dirty) {
      setPendingAction(action);
      return;
    }
    applyPendingAction(action);
  };

  useEffect(() => {
    if (!open) {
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
    if (!open) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    window.setTimeout(() => closeRef.current?.focus(), 20);

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      if (pendingAction || deleteTarget) return;
      attemptAction({ type: "close" });
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
    };
    // The handler intentionally uses the latest dialog state.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, dirty, saving, pendingAction, deleteTarget]);

  if (!open) return null;

  const handleCloseRequest = () => attemptAction({ type: "close" });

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

    const input: ProviderInput = {
      name: draft.name.trim(),
      baseUrl: draft.baseUrl.trim(),
      apiFormat: "openai-images",
      enabled: draft.enabled,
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

  const leftItems = providers;
  const listCount = providers.length;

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
        >
          <header className="provider-topbar">
            <div className="provider-title">
              <span className="eyebrow">MODEL PROVIDERS</span>
              <h2 id="provider-settings-title">模型供应商</h2>
              <p>管理图像 API 服务，配置后可在创作台中选择使用。</p>
            </div>
            <div className="provider-topbar-actions">
              <button
                type="button"
                className="button button-secondary provider-add-button"
                onClick={handleAddProvider}
                disabled={saving || (providers.length >= 20 && !isNew)}
              >
                <Plus size={15} />
                添加供应商
              </button>
              <button
                ref={closeRef}
                type="button"
                className="provider-close"
                onClick={handleCloseRequest}
                aria-label="关闭模型供应商设置"
              >
                <X size={19} />
              </button>
            </div>
          </header>

          <div className="provider-body">
            <aside className="provider-rail" aria-label="供应商列表">
              <div className="provider-rail-label">
                <span>已配置</span>
                <span>{listCount}</span>
              </div>
              <div className="provider-list">
                {isNew && draft && (
                  <button type="button" className="provider-list-item is-active is-draft">
                    <ProviderAvatar name={draft.name} />
                    <span className="provider-list-copy">
                      <span className="provider-list-name">{draft.name.trim() || "新供应商"}</span>
                      <span className="provider-list-meta">尚未保存</span>
                    </span>
                    <span className="provider-status-dot is-draft" />
                  </button>
                )}
                {leftItems.map((provider) => (
                  <button
                    key={provider.id}
                    type="button"
                    className={`provider-list-item ${selectedId === provider.id && !isNew ? "is-active" : ""}`}
                    onClick={() => handleSelect(provider)}
                  >
                    <ProviderAvatar name={provider.name} />
                    <span className="provider-list-copy">
                      <span className="provider-list-name">{provider.name}</span>
                      <span className="provider-list-meta">{provider.models.length} 个模型</span>
                    </span>
                    <span
                      className={`provider-status-dot ${provider.enabled ? "is-online" : "is-paused"}`}
                      title={provider.enabled ? "已启用" : "已停用"}
                    />
                  </button>
                ))}
                {!loading && leftItems.length === 0 && !isNew && (
                  <p className="provider-list-empty">还没有供应商</p>
                )}
              </div>
              <p className="provider-rail-note">
                密钥保存在本机服务端，不会回传到浏览器。
              </p>
            </aside>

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
                  <span className="eyebrow">CONNECT A SERVICE</span>
                  <h3>还没有模型供应商</h3>
                  <p>添加一个 OpenAI Images 兼容服务，配置模型后即可开始生成图像。</p>
                  <button type="button" className="button button-primary" onClick={handleAddProvider}>
                    <Plus size={15} />
                    添加第一个供应商
                  </button>
                </div>
              ) : (
                <form className="provider-form" onSubmit={(event) => void handleSave(event)}>
                  <div className="provider-form-scroll">
                  <div className="provider-form-head">
                    <div className="provider-form-identity">
                      <ProviderAvatar name={draft.name} large />
                      <div>
                        <span className="provider-form-kicker">
                          {isNew ? "NEW PROVIDER" : "CONNECTED SERVICE"}
                        </span>
                        <h3>{draft.name.trim() || (isNew ? "新供应商" : "供应商配置")}</h3>
                        <span className="provider-form-status">
                          <span
                            className={`provider-status-dot ${draft.enabled ? "is-online" : "is-paused"}`}
                          />
                          {draft.enabled ? "已启用" : "已停用"}
                          {draft.models.length > 0 && (
                            <span className="provider-form-model-count">
                              {draft.models.length} 个模型
                            </span>
                          )}
                        </span>
                      </div>
                    </div>
                    <div className="provider-switch">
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
                      <span>{draft.enabled ? "启用" : "停用"}</span>
                    </div>
                  </div>

                  {formError && (
                    <div className="provider-form-error" role="alert">
                      <AlertCircle size={15} />
                      {formError}
                    </div>
                  )}

                  <div className="provider-form-section">
                    <div className="provider-section-title">
                      <span>连接设置</span>
                      {!isNew && dirty && <span className="provider-unsaved">有未保存的修改</span>}
                    </div>

                    <div className="provider-field-row">
                      <label className="provider-field">
                        <span className="provider-field-label">供应商名称</span>
                        <input
                          ref={nameInputRef}
                          className="provider-input"
                          value={draft.name}
                          onChange={(event) => setDraft({ ...draft, name: event.target.value })}
                          placeholder="例如 OpenAI、墨折 AI"
                          maxLength={60}
                          disabled={saving}
                        />
                      </label>

                      <div className="provider-field">
                        <span className="provider-field-label">API 格式</span>
                        <div className="provider-format">
                          <Layers size={15} />
                          <span>OpenAI Images</span>
                          <span className="provider-format-tag">兼容</span>
                        </div>
                      </div>
                    </div>

                    <div className="provider-field">
                      <label className="provider-field-label" htmlFor="provider-base-url">
                        Base URL
                      </label>
                      <div className="provider-input-wrap">
                        <Server size={15} className="provider-input-icon" />
                        <input
                          id="provider-base-url"
                          className="provider-input has-icon"
                          value={draft.baseUrl}
                          onChange={(event) => setDraft({ ...draft, baseUrl: event.target.value })}
                          placeholder="https://api.openai.com/v1"
                          spellCheck={false}
                          autoComplete="off"
                          disabled={saving}
                        />
                      </div>
                      <span className="provider-field-hint">
                        填写包含 <code>/v1</code> 的接口根地址，系统会自动拼接
                        <code>/images/generations</code> 与 <code>/images/edits</code>。
                      </span>
                    </div>

                    <div className="provider-field">
                      <label className="provider-field-label" htmlFor="provider-api-key">
                        API Key
                        {draft.hasApiKey && (
                          <span className="provider-key-saved">
                            <Check size={11} />
                            已保存
                          </span>
                        )}
                      </label>
                      <div className="provider-input-wrap">
                        <KeyRound size={15} className="provider-input-icon" />
                        <input
                          id="provider-api-key"
                          className="provider-input has-icon has-action"
                          type={showKey ? "text" : "password"}
                          value={draft.apiKey}
                          onChange={(event) => setDraft({ ...draft, apiKey: event.target.value })}
                          placeholder={
                            draft.hasApiKey
                              ? `已保存 ${draft.keyHint ?? "••••••••"}，留空保持不变`
                              : "粘贴供应商的 API Key"
                          }
                          spellCheck={false}
                          autoComplete="new-password"
                          disabled={saving}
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
                      <span className="provider-field-hint">
                        密钥仅保存在服务端 <code>data/providers.json</code>，不会回传浏览器，
                        也不会出现在前端网络响应中。部分本地服务可留空。
                      </span>
                    </div>
                  </div>

                  <div className="provider-form-section">
                    <div className="provider-section-title">
                      <span>模型列表</span>
                      <span className="provider-model-counter">{draft.models.length}/30</span>
                    </div>

                    <div className="provider-models">
                      {draft.models.length === 0 ? (
                        <div className="provider-model-empty">
                          <ImageIcon size={18} />
                          <span>尚未添加模型，添加至少一个图像模型后才能保存。</span>
                        </div>
                      ) : (
                        draft.models.map((model) => (
                          <div className="provider-model-row" key={model.id}>
                            <span className="provider-model-icon">
                              <ImageIcon size={15} />
                            </span>
                            <span className="provider-model-copy">
                              <strong>{model.id}</strong>
                              <small>{model.label ?? "图像模型"}</small>
                            </span>
                            <span className="provider-model-tag">图像</span>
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
                        placeholder="输入模型 ID，例如 gpt-image-2"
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
                    <span className="provider-field-hint">
                      使用供应商提供的图像模型 ID。可在创作台的模型菜单中切换。
                    </span>
                  </div>

                  </div>

                  <div className="provider-form-footer">
                    <div className="provider-delete-area">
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
                    </div>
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
                        className="button button-primary provider-save-button"
                        disabled={saving || !dirty}
                      >
                        {saving ? <Loader2 size={15} className="spin" /> : <Save size={15} />}
                        {isNew ? "保存供应商" : "保存更改"}
                      </button>
                    </div>
                  </div>
                </form>
              )}
            </section>
          </div>
        </div>
      </div>

      <ConfirmDialog
        open={Boolean(pendingAction)}
        title="放弃未保存的修改？"
        description="当前供应商配置还有未保存的内容，切换或关闭后这些修改会丢失。"
        confirmLabel="放弃修改"
        cancelLabel="继续编辑"
        onConfirm={() => {
          if (pendingAction) applyPendingAction(pendingAction);
          setPendingAction(null);
        }}
        onClose={() => setPendingAction(null)}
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
