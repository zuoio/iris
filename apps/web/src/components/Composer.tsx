import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type DragEvent,
  type FormEvent,
  type RefObject,
} from "react";
import {
  AlertCircle,
  RefreshCw,
  ArrowUp,
  Check,
  ChevronDown,
  Frame,
  ImagePlus,
  Layers,
  Loader2,
  Settings2,
  Sparkles,
  X,
} from "lucide-react";
import {
  QUALITY_OPTIONS,
  RATIO_OPTIONS,
  RESOLUTION_OPTIONS,
  computeSize,
  getRatio,
  type QualityId,
} from "../../shared/constants";
import type { AppConfig, ModelInfo } from "../../shared/types";
import { BATCH_SIZE_OPTIONS } from "../lib/batch";
import type { BatchSize, DraftAttachment, GenerationSettings } from "../types";

import { ReferencePreview } from "./ReferencePreview";

interface ComposerProps {
  onMoveAttachment: (from: number, to: number) => void;
  config: AppConfig;
  settings: GenerationSettings;
  value: string;
  attachments: DraftAttachment[];
  inputRef: RefObject<HTMLTextAreaElement | null>;
  submitting: boolean;
  onValueChange: (value: string) => void;
  onSettingsChange: (settings: GenerationSettings) => void;
  onAddFiles: (files: File[]) => void;
  onRemoveAttachment: (localId: string) => void;
  onRetryAttachment: (attachment: DraftAttachment) => void;
  onSubmit: () => void;
  onOpenProviders: () => void;
}

type MenuId = "model" | "canvas" | "batch" | null;

const BATCH_OPTION_COPY: Record<BatchSize, { label: string; hint: string }> = {
  1: { label: "单张生成", hint: "每次生成 1 张" },
  2: { label: "2 张", hint: "一次生成 2 张，适合挑选" },
  3: { label: "3 张", hint: "一次生成 3 张，更多选择" },
  4: { label: "4 张", hint: "一次生成 4 张，适合对比" },
};

export function Composer({
  config,
  settings,
  value,
  attachments,
  inputRef,
  submitting,
  onValueChange,
  onSettingsChange,
  onAddFiles,
  onMoveAttachment, onRemoveAttachment,
  onRetryAttachment,
  onSubmit,
  onOpenProviders,
}: ComposerProps) {
  const [preview, setPreview] = useState<number | null>(null);
  const [dropIndex, setDropIndex] = useState<number | null>(null);
  const pointer = useRef<{ x: number; y: number; moved: boolean } | null>(null);
  const [openMenu, setOpenMenu] = useState<MenuId>(null);
  const [dragging, setDragging] = useState(false);
  const [composing, setComposing] = useState(false);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const rootRef = useRef<HTMLDivElement>(null);

  const activeModel = config.models.find(
    (model) => model.id === settings.model && model.providerId === settings.providerId,
  );
  const modelGroups = useMemo(() => {
    const groups = new Map<string, { providerId: string; providerName: string; models: ModelInfo[] }>();
    for (const model of config.models) {
      const group = groups.get(model.providerId) ?? {
        providerId: model.providerId,
        providerName: model.providerName,
        models: [],
      };
      group.models.push(model);
      groups.set(model.providerId, group);
    }
    return [...groups.values()];
  }, [config.models]);
  const availableQualities = QUALITY_OPTIONS.filter((quality) =>
    activeModel?.qualities.includes(quality.id),
  );
  const dimensions = computeSize(settings.ratio, settings.resolution);
  const isAutoRatio = settings.ratio === "auto";
  const ratioLabel = getRatio(settings.ratio).label;
  const uploading = attachments.some((attachment) => attachment.status === "uploading");
  const failedAttachment = attachments.some((attachment) => attachment.status === "error");
  const canSubmit =
    value.trim().length > 0 &&
    !submitting &&
    !uploading &&
    !failedAttachment &&
    Boolean(config.configured) &&
    Boolean(activeModel);

  useEffect(() => {
    const textarea = inputRef.current;
    if (!textarea) return;
    textarea.style.height = "0px";
    textarea.style.height = `${Math.min(textarea.scrollHeight, 192)}px`;
  }, [value, inputRef]);

  useEffect(() => {
    if (!openMenu) return;
    const handlePointerDown = (event: PointerEvent) => {
      if (!rootRef.current?.contains(event.target as Node)) setOpenMenu(null);
    };
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setOpenMenu(null);
    };
    document.addEventListener("pointerdown", handlePointerDown);
    document.addEventListener("keydown", handleKeyDown);
    return () => {
      document.removeEventListener("pointerdown", handlePointerDown);
      document.removeEventListener("keydown", handleKeyDown);
    };
  }, [openMenu]);

  const handleFileInput = (files: FileList | null) => {
    if (!files?.length) return;
    onAddFiles(Array.from(files));
    if (fileInputRef.current) fileInputRef.current.value = "";
  };

  const handleSubmit = (event?: FormEvent) => {
    event?.preventDefault();
    if (!canSubmit) return;
    onSubmit();
  };

  const selectModel = (nextModel: ModelInfo) => {
    const nextQuality = nextModel.qualities.includes(settings.quality) ? settings.quality : "auto";
    onSettingsChange({
      ...settings,
      providerId: nextModel.providerId,
      model: nextModel.id,
      quality: nextQuality,
    });
    setOpenMenu(null);
  };

  const selectQuality = (quality: QualityId) => {
    onSettingsChange({ ...settings, quality });
  };

  const selectBatchSize = (batchSize: BatchSize) => {
    onSettingsChange({ ...settings, batchSize });
    setOpenMenu(null);
  };

  const handleDragEnter = (event: DragEvent<HTMLFormElement>) => {
    if (!Array.from(event.dataTransfer.types).includes("Files")) return;
    event.preventDefault();
    setDragging(true);
  };

  const handleDragOver = (event: DragEvent<HTMLFormElement>) => {
    if (!Array.from(event.dataTransfer.types).includes("Files")) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = "copy";
  };

  const handleDragLeave = (event: DragEvent<HTMLFormElement>) => {
    if (event.currentTarget.contains(event.relatedTarget as Node | null)) return;
    setDragging(false);
  };

  const handleDrop = (event: DragEvent<HTMLFormElement>) => {
    event.preventDefault();
    setDragging(false);
    const files = Array.from(event.dataTransfer.files);
    if (files.length) onAddFiles(files);
  };

  return (
    <div className="composer-wrap" ref={rootRef}>
      {preview !== null && <ReferencePreview items={attachments.filter((item) => item.previewUrl).map((item) => ({
        id: item.localId, name: item.name, url: item.previewUrl,
      }))} index={preview} onChange={setPreview} onClose={() => setPreview(null)} />}
      <form
        className={`composer ${dragging ? "is-dragging" : ""}`}
        onSubmit={handleSubmit}
        onDragEnter={handleDragEnter}
        onDragOver={handleDragOver}
        onDragLeave={handleDragLeave}
        onDrop={handleDrop}
      >
        {dragging && (
          <div className="drop-layer">
            <ImagePlus size={23} strokeWidth={1.6} />
            <span>松开以添加参考图</span>
          </div>
        )}

        {attachments.length > 0 && (
          <div className="attachment-strip" aria-label="参考图">
            {attachments.map((attachment, index) => (
              <div
                key={attachment.localId} data-slot={index} data-target={dropIndex === index}
                className={`attachment ${attachment.status === "error" ? "has-error" : ""}`}
                title={attachment.status === "error" ? attachment.error : attachment.name}
              >
                <button className="attachment-preview" type="button" disabled={submitting}
                  aria-label={`预览参考图 ${index + 1}：${attachment.name}，左右方向键排序`}
                  title="点击预览，拖动或用左右方向键排序"
                  onPointerDown={(event) => {
                    if (!event.isPrimary || event.button !== 0) return;
                    pointer.current = { x: event.clientX, y: event.clientY, moved: false };
                    event.currentTarget.setPointerCapture(event.pointerId);
                  }}
                  onPointerMove={(event) => {
                    const start = pointer.current;
                    if (!start || !event.currentTarget.hasPointerCapture(event.pointerId)) return;
                    if (Math.hypot(event.clientX - start.x, event.clientY - start.y) < 5 && !start.moved) return;
                    start.moved = true;
                    const slot = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>(".attachment");
                    setDropIndex(slot ? Number(slot.dataset.slot) : null);
                  }}
                  onPointerUp={() => {
                    if (pointer.current?.moved && dropIndex !== null) onMoveAttachment(index, dropIndex);
                    setDropIndex(null);
                  }}
                  onPointerCancel={() => { pointer.current = null; setDropIndex(null); }}
                  onClick={(event) => {
                    if (attachment.previewUrl && (!event.detail || !pointer.current?.moved)) setPreview(attachments.slice(0, index).filter((item) => item.previewUrl).length);
                    pointer.current = null;
                  }}
                  onKeyDown={(event) => {
                    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
                    event.preventDefault();
                    onMoveAttachment(index, index + (event.key === "ArrowLeft" ? -1 : 1));
                  }}>
                  {attachment.previewUrl && <img draggable={false} src={attachment.previewUrl} alt={attachment.name} referrerPolicy="no-referrer" />}
                  <span>{index + 1}</span>
                </button>
                {attachment.status === "uploading" && (
                  <span className="attachment-overlay" role="status" aria-label={`正在准备参考图 ${attachment.name}`}>
                    <Loader2 size={15} className="spin" />
                  </span>
                )}
                {attachment.status === "error" && (attachment.materialId ? (
                  <button type="button" className="attachment-overlay is-error" title={attachment.error}
                    aria-label={`重试参考图 ${attachment.name}：${attachment.error ?? "准备失败"}`}
                    onClick={() => onRetryAttachment(attachment)}><RefreshCw size={15} /></button>
                ) : (
                  <span className="attachment-overlay is-error"><AlertCircle size={15} /></span>
                ))}
                <button
                  type="button"
                  className="attachment-remove"
                  aria-label={`移除参考图 ${attachment.name}`}
                  onClick={() => onRemoveAttachment(attachment.localId)}
                >
                  <X size={12} strokeWidth={2.4} />
                </button>
              </div>
            ))}
            <span className="attachment-count">
              {attachments.length}/{config.maxReferences}
            </span>
          </div>
        )}

        <textarea
          ref={inputRef}
          className="prompt-input"
          value={value}
          readOnly={submitting}
          rows={1}
          maxLength={config.maxPromptChars}
          placeholder="描述画面、光线、构图与质感…"
          aria-label="图像提示词"
          onChange={(event) => onValueChange(event.target.value)}
          onFocus={() => setOpenMenu(null)}
          onCompositionStart={() => setComposing(true)}
          onCompositionEnd={() => setComposing(false)}
          onPaste={(event) => {
            const files = Array.from(event.clipboardData.files);
            if (files.length) {
              event.preventDefault();
              onAddFiles(files);
            }
          }}
          onKeyDown={(event) => {
            if (event.key === "Enter" && !event.shiftKey && !composing && !event.nativeEvent.isComposing) {
              event.preventDefault();
              handleSubmit();
            }
          }}
        />

        <div className="composer-toolbar">
          <div className="composer-tools">
            <input
              ref={fileInputRef}
              type="file"
              accept="image/png,image/jpeg,image/webp,image/gif"
              multiple
              hidden
              tabIndex={-1}
              onChange={(event) => handleFileInput(event.target.files)}
            />
            <button
              type="button"
              className="tool-button tool-button-icon"
              onClick={() => {
                setOpenMenu(null);
                fileInputRef.current?.click();
              }}
              aria-label="添加参考图"
              title="添加参考图"
              disabled={attachments.length >= config.maxReferences}
            >
              <ImagePlus size={17} strokeWidth={1.8} />
            </button>

            <div className="tool-menu-wrap">
              <button
                type="button"
                className={`tool-button ${openMenu === "batch" ? "is-open" : ""}`}
                onClick={() => setOpenMenu(openMenu === "batch" ? null : "batch")}
                aria-haspopup="menu"
                aria-expanded={openMenu === "batch"}
                aria-label={`批量生成：${settings.batchSize} 张`}
                title="批量生成"
              >
                <Layers size={14} strokeWidth={1.8} />
                <span className="tool-label">
                  {settings.batchSize > 1 ? `批量 ${settings.batchSize} 张` : "1 张"}
                </span>
                <ChevronDown size={13} className="tool-chevron" />
              </button>

              {openMenu === "batch" && (
                <div className="popover batch-popover" role="menu" aria-label="批量生成">
                  <div className="popover-head">
                    <div>
                      <span className="popover-eyebrow">BATCH</span>
                      <strong>批量生成</strong>
                    </div>
                    <button
                      type="button"
                      className="popover-close"
                      onClick={() => setOpenMenu(null)}
                      aria-label="关闭批量生成"
                    >
                      <X size={15} />
                    </button>
                  </div>

                  <div className="batch-options">
                    {BATCH_SIZE_OPTIONS.map((size) => {
                      const selected = settings.batchSize === size;
                      const copy = BATCH_OPTION_COPY[size];
                      return (
                        <button
                          key={size}
                          type="button"
                          className={`batch-option ${selected ? "is-selected" : ""}`}
                          onClick={() => selectBatchSize(size)}
                          role="menuitemradio"
                          aria-checked={selected}
                        >
                          <span className="batch-option-count" aria-hidden="true">{size}</span>
                          <span className="batch-option-copy">
                            <span className="batch-option-title">{copy.label}</span>
                            <span className="batch-option-hint">{copy.hint}</span>
                          </span>
                          {selected && <Check size={16} className="batch-check" />}
                        </button>
                      );
                    })}
                  </div>

                  <div className="popover-footnote">
                    一次发送会生成多张画面，结果都会进入作品库。
                  </div>
                </div>
              )}
            </div>

            <div className="tool-menu-wrap">
              <button
                type="button"
                className={`tool-button ${openMenu === "model" ? "is-open" : ""}`}
                onClick={() => setOpenMenu(openMenu === "model" ? null : "model")}
                aria-haspopup="menu"
                aria-expanded={openMenu === "model"}
                title={activeModel ? `${activeModel.providerName} · ${activeModel.label}` : "选择模型"}
              >
                <Sparkles size={14} strokeWidth={1.8} />
                <span className="tool-label">{activeModel?.label ?? "选择模型"}</span>
                <ChevronDown size={13} className="tool-chevron" />
              </button>

              {openMenu === "model" && (
                <div className="popover model-popover" role="menu" aria-label="选择模型">
                  <div className="popover-head">
                    <div>
                      <span className="popover-eyebrow">MODEL</span>
                      <strong>选择模型</strong>
                    </div>
                    <button
                      type="button"
                      className="popover-close"
                      onClick={() => setOpenMenu(null)}
                      aria-label="关闭模型选择"
                    >
                      <X size={15} />
                    </button>
                  </div>

                  {modelGroups.length === 0 ? (
                    <div className="model-menu-empty">
                      <span className="model-menu-empty-icon">
                        <Sparkles size={18} />
                      </span>
                      <strong>还没有可用模型</strong>
                      <p>先在模型供应商中添加图像服务和模型，才能开始生成。</p>
                      <button
                        type="button"
                        className="button button-primary"
                        onClick={() => {
                          setOpenMenu(null);
                          onOpenProviders();
                        }}
                      >
                        <Settings2 size={14} />
                        配置模型供应商
                      </button>
                    </div>
                  ) : (
                    <>
                      <div className="model-groups">
                        {modelGroups.map((group) => (
                          <div className="model-group" key={group.providerId}>
                            <div className="model-group-head">
                              <span className="model-provider-mark">
                                {Array.from(group.providerName)[0]?.toUpperCase() ?? "M"}
                              </span>
                              <span>{group.providerName}</span>
                              <span className="model-group-count">{group.models.length}</span>
                            </div>
                            <div className="model-options">
                              {group.models.map((model) => {
                                const selected =
                                  model.id === settings.model &&
                                  model.providerId === settings.providerId;
                                return (
                                  <button
                                    key={`${model.providerId}:${model.id}`}
                                    type="button"
                                    className={`model-option ${selected ? "is-selected" : ""}`}
                                    onClick={() => selectModel(model)}
                                    role="menuitemradio"
                                    aria-checked={selected}
                                  >
                                    <span className="model-option-mark" />
                                    <span className="model-option-copy">
                                      <span className="model-option-title">{model.label}</span>
                                      <span className="model-option-id">{model.id}</span>
                                    </span>
                                    {selected && <Check size={16} className="model-check" />}
                                  </button>
                                );
                              })}
                            </div>
                          </div>
                        ))}
                      </div>
                      <div className="popover-manage">
                        <span>模型由本地配置的供应商提供</span>
                        <button
                          type="button"
                          className="popover-manage-button"
                          onClick={() => {
                            setOpenMenu(null);
                            onOpenProviders();
                          }}
                        >
                          <Settings2 size={13} />
                          管理供应商
                        </button>
                      </div>
                    </>
                  )}
                </div>
              )}
            </div>

            <div className="tool-menu-wrap">
              <button
                type="button"
                className={`tool-button ${openMenu === "canvas" ? "is-open" : ""}`}
                onClick={() => setOpenMenu(openMenu === "canvas" ? null : "canvas")}
                aria-haspopup="dialog"
                aria-expanded={openMenu === "canvas"}
                title="画布设置"
              >
                <Frame size={14} strokeWidth={1.8} />
                <span className="tool-label">
                  {ratioLabel}
                  {!isAutoRatio && (
                    <span className="tool-label-dim"> · {settings.resolution.toUpperCase()}</span>
                  )}
                </span>
                <ChevronDown size={13} className="tool-chevron" />
              </button>

              {openMenu === "canvas" && (
                <div className="popover canvas-popover" role="dialog" aria-label="画布设置">
                  <div className="popover-head">
                    <div>
                      <span className="popover-eyebrow">CANVAS</span>
                      <strong>画布设置</strong>
                    </div>
                    <button
                      type="button"
                      className="popover-close"
                      onClick={() => setOpenMenu(null)}
                      aria-label="关闭画布设置"
                    >
                      <X size={15} />
                    </button>
                  </div>

                  <div className="canvas-section">
                    <div className="canvas-section-head">
                      <span>比例</span>
                      <span className="canvas-readout">{ratioLabel}</span>
                    </div>
                    <div className="ratio-grid">
                      {RATIO_OPTIONS.map((ratio) => {
                        const scale = Math.min(30 / ratio.width, 20 / ratio.height);
                        const glyphWidth = Math.max(10, Math.round(ratio.width * scale));
                        const glyphHeight = Math.max(10, Math.round(ratio.height * scale));
                        return (
                          <button
                            key={ratio.id}
                            type="button"
                            className={`ratio-option ${settings.ratio === ratio.id ? "is-selected" : ""}`}
                            onClick={() => onSettingsChange({ ...settings, ratio: ratio.id })}
                            aria-pressed={settings.ratio === ratio.id}
                            aria-label={`比例 ${ratio.label}，${ratio.hint}`}
                            title={`${ratio.label} · ${ratio.hint}`}
                          >
                            <span className="ratio-glyph-wrap">
                              {ratio.automatic ? (
                                <span className="ratio-glyph is-auto" />
                              ) : (
                                <span
                                  className="ratio-glyph"
                                  style={{ width: `${glyphWidth}px`, height: `${glyphHeight}px` }}
                                />
                              )}
                            </span>
                            <span>{ratio.label}</span>
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  <div className="canvas-section">
                    <div className="canvas-section-head">
                      <span>分辨率</span>
                      <span className="canvas-readout">
                        {isAutoRatio ? "由模型决定" : `${dimensions.width} × ${dimensions.height} px`}
                      </span>
                    </div>
                    {isAutoRatio ? (
                      <div className="canvas-auto-note">
                        <Sparkles size={14} aria-hidden="true" />
                        <span>自动比例会将尺寸交由模型决定，分辨率选项暂不生效。</span>
                      </div>
                    ) : (
                      <div className="resolution-list">
                        {RESOLUTION_OPTIONS.map((resolution) => {
                          const size = computeSize(settings.ratio, resolution.id);
                          return (
                            <button
                              key={resolution.id}
                              type="button"
                              className={`resolution-option ${settings.resolution === resolution.id ? "is-selected" : ""}`}
                              onClick={() =>
                                onSettingsChange({ ...settings, resolution: resolution.id })
                              }
                              aria-pressed={settings.resolution === resolution.id}
                            >
                              <span className="resolution-copy">
                                <strong>{resolution.label}</strong>
                                <small>{resolution.hint}</small>
                              </span>
                              <span className="resolution-size">
                                {size.width} × {size.height}
                              </span>
                              {settings.resolution === resolution.id && (
                                <Check size={14} className="resolution-check" />
                              )}
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </div>

                  {availableQualities.length > 1 && (
                    <div className="canvas-section">
                      <div className="canvas-section-head">
                        <span>质量</span>
                        <span className="canvas-readout">按需选择</span>
                      </div>
                      <div className="quality-pills">
                        {availableQualities.map((quality) => (
                          <button
                            key={quality.id}
                            type="button"
                            className={`quality-pill ${settings.quality === quality.id ? "is-selected" : ""}`}
                            onClick={() => selectQuality(quality.id)}
                            aria-pressed={settings.quality === quality.id}
                            title={quality.hint}
                          >
                            {quality.label}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}

                  <div className="canvas-summary">
                    <span>预计输出</span>
                    <strong>
                      {isAutoRatio
                        ? "由模型决定"
                        : `${dimensions.width} × ${dimensions.height} px`}
                    </strong>
                  </div>
                </div>
              )}
            </div>
          </div>

          <div className="composer-submit">
            <span className="submit-hint">
              {!config.configured
                ? "请先配置模型供应商"
                : !activeModel
                  ? "请选择可用模型"
                  : uploading
                    ? "参考图准备中…"
                    : failedAttachment
                      ? "请重试或移除准备失败的参考图"
                      : submitting
                        ? "正在提交任务…"
                        : settings.batchSize > 1
                          ? `将提交 ${settings.batchSize} 张 · Enter 发送`
                          : "Enter 发送 · Shift + Enter 换行"}
            </span>
            <button
              type="submit"
              className={`send-button ${submitting ? "is-loading" : ""}`}
              disabled={!canSubmit}
              aria-label={submitting ? "正在提交" : "开始生成"}
              title={submitting ? "正在提交" : "开始生成"}
            >
              {submitting ? (
                <Loader2 size={18} className="spin" />
              ) : (
                <ArrowUp size={19} strokeWidth={2.2} />
              )}
            </button>
          </div>
        </div>
      </form>
      <p className="composer-disclaimer">
        生成内容由 AI 提供，请自行判断使用。图片默认保存在本机。
      </p>
    </div>
  );
}
