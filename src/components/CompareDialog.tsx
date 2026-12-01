import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type ChangeEvent,
  type KeyboardEvent as ReactKeyboardEvent,
  type MouseEvent as ReactMouseEvent,
  type PointerEvent as ReactPointerEvent,
} from "react";
import { createPortal } from "react-dom";
import {
  Check,
  Columns2,
  Crosshair,
  ImagePlus,
  Layers2,
  Loader2,
  Maximize2,
  MoveHorizontal,
  MoveVertical,
  RotateCcw,
  Upload,
  X,
} from "lucide-react";
import { ImageCropDialog, formatRatio, type CroppedImageResult } from "./ImageCropDialog";
import { clamp, getBaseCrop, sameRatio, type CropRect } from "../lib/imageCrop";

export type CompareImageKind = "result" | "reference" | "batch" | "local";

export interface CompareImageSource {
  id: string;
  url: string;
  width: number;
  height: number;
  label: string;
  kind: CompareImageKind;
  /** True when the pixels were produced by the crop dialog, not by the original source. */
  cropped?: boolean;
}

type CompareMode = "side-by-side" | "before-after" | "horizontal" | "vertical";

interface CompareDialogProps {
  base: CompareImageSource;
  references: CompareImageSource[];
  siblings: CompareImageSource[];
  onClose: () => void;
}

interface Point {
  x: number;
  y: number;
}

const MODES: Array<{ id: CompareMode; label: string; hint: string; icon: typeof Columns2 }> = [
  {
    id: "side-by-side",
    label: "左右对比",
    hint: "两张图缩放到相同高度并排显示，缩放与平移同步。",
    icon: Columns2,
  },
  {
    id: "before-after",
    label: "前后对比",
    hint: "两张图完全重叠，按住下方按钮查看底部图片。",
    icon: Layers2,
  },
  {
    id: "horizontal",
    label: "横向对比",
    hint: "竖直分割线左右两侧分别展示两张图，可左右拖动。",
    icon: MoveHorizontal,
  },
  {
    id: "vertical",
    label: "纵向对比",
    hint: "水平分割线上下两侧分别展示两张图，可上下拖动。",
    icon: MoveVertical,
  },
];

const BASE_LABEL = "当前生图";
const MIN_ZOOM = 1;
const MAX_ZOOM = 4;
const SPLIT_MIN = 2;
const SPLIT_MAX = 98;

function splitBounds(mode: CompareMode): { min: number; max: number } {
  return {
    min: mode === "horizontal" ? SPLIT_MIN : 4,
    max: mode === "horizontal" ? SPLIT_MAX : 96,
  };
}

function sizeKey(image: CompareImageSource): string {
  return `${image.width}×${image.height}`;
}

/** Local shim so the stage style stays typed without importing CSS types. */
type CSSPropertiesLike = Record<string, string | number>;

/**
 * The stage height is capped in CSS (`--compare-stage-max`), so width and
 * height always derive from the base ratio and never from the image itself.
 */
function stageStyle(base: CompareImageSource): CSSPropertiesLike {
  return {
    aspectRatio: `${base.width} / ${base.height}`,
    height: "var(--compare-stage-max)",
    width: "auto",
  };
}

function halfWidthFor(base: CompareImageSource): string {
  return `calc(var(--compare-stage-max) * ${((base.width / 2) / base.height).toFixed(6)})`;
}

export function CompareDialog({ base, references, siblings, onClose }: CompareDialogProps) {
  const [source, setSource] = useState<CompareImageSource | null>(null);
  const [pending, setPending] = useState<CompareImageSource | null>(null);
  const [localImages, setLocalImages] = useState<CompareImageSource[]>([]);
  const [localError, setLocalError] = useState<string | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const transientUrlsRef = useRef<Set<string>>(new Set());
  const localSeqRef = useRef(0);

  useEffect(() => {
    const urls = transientUrlsRef.current;
    return () => {
      for (const url of urls) URL.revokeObjectURL(url);
      urls.clear();
    };
  }, []);

  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      // The crop view owns Escape first so crop edits are not lost by accident.
      if (event.key !== "Escape") return;
      if (pending) {
        setPending(null);
        return;
      }
      onClose();
    };
    window.addEventListener("keydown", handleKeyDown);
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [onClose, pending]);

  const handleCropped = (candidate: CompareImageSource, result: CroppedImageResult) => {
    transientUrlsRef.current.add(result.url);
    const cropped: CompareImageSource = {
      ...candidate,
      url: result.url,
      width: result.width,
      height: result.height,
      cropped: true,
    };
    if (candidate.kind === "local") {
      // Keep the selection list pointing at the cropped pixels so re-picking works.
      setLocalImages((current) => current.map((item) => (item.id === candidate.id ? cropped : item)));
    }
    setPending(null);
    setSource(cropped);
  };

  const chooseImage = (image: CompareImageSource) => {
    setLocalError(null);
    if (sameRatio(base, image)) {
      setSource(image);
      return;
    }
    // Ratios must match before the viewer opens; the crop step supplies the ratio.
    setPending(image);
  };

  const handleLocalFile = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = "";
    if (!file) return;
    if (!file.type.startsWith("image/")) {
      setLocalError("请选择 PNG、JPG、WebP 或 GIF 图片。");
      return;
    }
    const url = URL.createObjectURL(file);
    const probe = new Image();
    probe.onload = () => {
      if (probe.naturalWidth === 0 || probe.naturalHeight === 0) {
        URL.revokeObjectURL(url);
        setLocalError("无法读取这张图片，请换一张再试。");
        return;
      }
      transientUrlsRef.current.add(url);
      localSeqRef.current += 1;
      const local: CompareImageSource = {
        id: `local-${Date.now()}-${localSeqRef.current}`,
        url,
        width: probe.naturalWidth,
        height: probe.naturalHeight,
        label: file.name,
        kind: "local",
      };
      setLocalImages((current) => [...current, local]);
      setLocalError(null);
      chooseImage(local);
    };
    probe.onerror = () => {
      URL.revokeObjectURL(url);
      setLocalError("无法读取这张图片，请换一张再试。");
    };
    probe.src = url;
  };

  const groups = useMemo(
    () => [
      { id: "reference", label: "参考图", hint: "本次生成使用的参考图", icon: ImagePlus, items: references },
      { id: "batch", label: "同一批图片", hint: "同一批生成的其他结果", icon: Columns2, items: siblings },
      { id: "local", label: "本地图片", hint: "从设备中选择任意图片", icon: Upload, items: localImages },
    ],
    [localImages, references, siblings],
  );

  const handleBackdrop = (event: ReactMouseEvent<HTMLDivElement>) => {
    if (event.target === event.currentTarget) onClose();
  };

  const body = source ? (
    <CompareViewer base={base} selected={source} onBack={() => setSource(null)} onClose={onClose} />
  ) : pending ? (
    <div className="compare-dialog-card" role="dialog" aria-modal="true" aria-labelledby="compare-crop-heading">
      <ImageCropDialog
        image={{ id: pending.id, url: pending.url, width: pending.width, height: pending.height, label: pending.label }}
        targetRatio={base.width / base.height}
        onCancel={() => setPending(null)}
        onConfirm={(result) => handleCropped(pending, result)}
      />
    </div>
  ) : (
    <div className="compare-dialog-card" role="dialog" aria-modal="true" aria-labelledby="compare-select-title">
      <header className="compare-dialog-head">
        <div>
          <span className="compare-eyebrow">图片对比</span>
          <h2 id="compare-select-title">选择一张图片进行对比</h2>
          <p>
            对比基准为 {BASE_LABEL} {formatRatio(base.width / base.height)} · {sizeKey(base)}，比例不同时会先裁剪。
          </p>
        </div>
        <button type="button" className="modal-close" onClick={onClose} aria-label="关闭图片对比">
          <X size={18} />
        </button>
      </header>

      <div className="compare-source-groups">
        <section className="compare-base-card" aria-label="对比基准">
          <img src={base.url} alt="" />
          <div>
            <strong>{BASE_LABEL}</strong>
            <span>
              {formatRatio(base.width / base.height)} · {sizeKey(base)} px
            </span>
          </div>
        </section>

        {groups.map(({ id, label, hint, icon: Icon, items }) => (
          <section className="compare-source-group" key={id}>
            <div className="compare-source-heading">
              <Icon size={16} />
              <h3>{label}</h3>
              <span>{items.length}</span>
              <em>{hint}</em>
            </div>
            {items.length > 0 ? (
              <div className="compare-source-grid">
                {items.map((image) => {
                  const matched = sameRatio(base, image);
                  return (
                    <button
                      type="button"
                      className="compare-source-card"
                      key={image.id}
                      onClick={() => chooseImage(image)}
                      title={matched ? `${image.label}，可直接对比` : `${image.label}，需要先裁剪为 ${formatRatio(base.width / base.height)}`}
                    >
                      <span className="compare-source-thumb">
                        <img src={image.url} alt="" loading="lazy" />
                        <span className={`compare-ratio-tag ${matched ? "is-match" : "is-crop"}`}>
                          {matched ? formatRatio(image.width / image.height) : `裁剪为 ${formatRatio(base.width / base.height)}`}
                        </span>
                        {image.cropped && <span className="compare-cropped-tag">已裁剪</span>}
                      </span>
                      <span className="compare-source-name">{image.label}</span>
                    </button>
                  );
                })}
              </div>
            ) : (
              <p className="compare-source-empty">
                {id === "local" ? "还没有选择本地图片" : "暂无可选图片"}
              </p>
            )}
            {id === "local" && (
              <button type="button" className="compare-upload-button" onClick={() => inputRef.current?.click()}>
                <Upload size={15} />
                选择图片
              </button>
            )}
          </section>
        ))}
        {localError && <p className="compare-form-error">{localError}</p>}
      </div>

      <input ref={inputRef} type="file" accept="image/png,image/jpeg,image/webp,image/gif" hidden onChange={handleLocalFile} />
      <footer className="compare-dialog-foot">
        <span className="compare-source-note">比例一致时直接进入对比，否则先裁剪</span>
        <button type="button" className="button button-secondary" onClick={onClose}>
          取消
        </button>
      </footer>
    </div>
  );

  return createPortal(
    <div className="modal-layer compare-modal-layer" onMouseDown={handleBackdrop}>
      {body}
    </div>,
    document.body,
  );
}

function CompareViewer({
  base,
  selected,
  onBack,
  onClose,
}: {
  base: CompareImageSource;
  selected: CompareImageSource;
  onBack: () => void;
  onClose: () => void;
}) {
  const [mode, setMode] = useState<CompareMode>("side-by-side");
  const [fit, setFit] = useState<"height" | "width">("height");
  const [fullscreen, setFullscreen] = useState(false);
  const [zoom, setZoom] = useState(MIN_ZOOM);
  const [pan, setPan] = useState<Point>({ x: 0, y: 0 });
  const [split, setSplit] = useState(50);
  const [holding, setHolding] = useState(false);
  const stageRef = useRef<HTMLDivElement>(null);
  const panDragRef = useRef<{ pointerId: number; startX: number; startY: number; pan: Point } | null>(null);
  const splitDragRef = useRef<number | null>(null);
  const zoomRef = useRef(zoom);
  zoomRef.current = zoom;

  const ratio = base.width / base.height;
  const activeMode = MODES.find((entry) => entry.id === mode) ?? MODES[0];

  useLayoutEffect(() => {
    setZoom(MIN_ZOOM);
    setPan({ x: 0, y: 0 });
    setSplit(50);
    setHolding(false);
  }, [base.id, selected.id]);

  useEffect(() => {
    // Mode switches keep the zoom level but re-center so both images stay comparable.
    setPan({ x: 0, y: 0 });
    setHolding(false);
  }, [mode]);

  const setZoomLevel = useCallback((next: number) => {
    const value = clamp(next, MIN_ZOOM, MAX_ZOOM);
    setZoom(value);
    if (value === MIN_ZOOM) setPan({ x: 0, y: 0 });
  }, []);

  useEffect(() => {
    const stage = stageRef.current;
    if (!stage) return;
    const handleWheel = (event: WheelEvent) => {
      if (!event.deltaY) return;
      event.preventDefault();
      // The stage never scrolls, so the wheel is free to drive the shared zoom.
      setZoomLevel(zoomRef.current * Math.exp(-event.deltaY * 0.0012));
    };
    stage.addEventListener("wheel", handleWheel, { passive: false });
    return () => stage.removeEventListener("wheel", handleWheel);
  }, [setZoomLevel]);

  const updatePan = useCallback((event: ReactPointerEvent<HTMLElement>) => {
    const drag = panDragRef.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    setPan({
      x: drag.pan.x + (event.clientX - drag.startX),
      y: drag.pan.y + (event.clientY - drag.startY),
    });
  }, []);

  const startPan = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    const target = event.target as HTMLElement;
    // Divider handles own their drag gestures.
    if (target.closest(".compare-divider")) return;
    if (event.pointerType === "touch" && !event.isPrimary) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    panDragRef.current = { pointerId: event.pointerId, startX: event.clientX, startY: event.clientY, pan };
  };

  const endPan = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (panDragRef.current?.pointerId !== event.pointerId) return;
    panDragRef.current = null;
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }
  };

  const updateSplitFromPointer = useCallback(
    (clientX: number, clientY: number) => {
      const stage = stageRef.current;
      if (!stage) return;
      const rect = stage.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return;
      const value =
        mode === "horizontal"
          ? ((clientX - rect.left) / rect.width) * 100
          : ((clientY - rect.top) / rect.height) * 100;
      const bounds = splitBounds(mode);
      setSplit(clamp(value, bounds.min, bounds.max));
    },
    [mode],
  );

  const handleSplitPointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    event.stopPropagation();
    event.preventDefault();
    event.currentTarget.setPointerCapture(event.pointerId);
    splitDragRef.current = event.pointerId;
    updateSplitFromPointer(event.clientX, event.clientY);
  };

  const handleSplitPointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (splitDragRef.current !== event.pointerId) return;
    updateSplitFromPointer(event.clientX, event.clientY);
  };

  const endSplitDrag = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (splitDragRef.current !== event.pointerId) return;
    splitDragRef.current = null;
    if (event.currentTarget.hasPointerCapture(event.pointerId)) {
      event.currentTarget.releasePointerCapture(event.pointerId);
    }
  };

  const handleSplitKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
    const bounds = splitBounds(mode);
    const step = event.shiftKey ? 10 : 1;
    let next: number | null = null;
    const towardsEnd = (event.key === "ArrowRight" || event.key === "ArrowDown" || event.key === "End");
    const towardsStart = (event.key === "ArrowLeft" || event.key === "ArrowUp" || event.key === "Home");
    if (event.key === "Enter" || event.key === " ") next = Math.abs(split - 50) < 1 ? bounds.min : 50;
    else if (towardsEnd) next = event.key === "End" ? bounds.max : split + step;
    else if (towardsStart) next = event.key === "Home" ? bounds.min : split - step;
    if (next === null) return;
    event.preventDefault();
    event.stopPropagation();
    setSplit(clamp(next, bounds.min, bounds.max));
  };

  const resetView = () => {
    setZoom(MIN_ZOOM);
    setPan({ x: 0, y: 0 });
    setSplit(50);
  };

  const handleHoldKey = (event: ReactKeyboardEvent<HTMLButtonElement>) => {
    if (event.key !== " " && event.key !== "Enter") return;
    event.preventDefault();
    if (event.key === "Enter" && !event.repeat) setHolding((current) => !current);
    else setHolding(true);
  };

  const handleHoldKeyUp = (event: ReactKeyboardEvent<HTMLButtonElement>) => {
    if (event.key === " ") setHolding(false);
  };

  const clip = mode === "horizontal" ? `inset(0 ${100 - split}% 0 0)` : `inset(0 0 ${100 - split}% 0)`;
  const transform = `translate(${pan.x}px, ${pan.y}px) scale(${zoom})`;
  const imageStyle = (extra?: Record<string, string>) => ({ transform, ...extra });
  const overlayLabel = selected.label.length > 18 ? `${selected.label.slice(0, 17)}…` : selected.label;
  const halfWidth = halfWidthFor(base);
  const clipping = mode === "horizontal" || mode === "vertical";

  return (
    <div
      className={`compare-dialog-card compare-dialog-card-viewer ${fullscreen ? "is-fullscreen" : ""}`}
      role="dialog"
      aria-modal="true"
      aria-labelledby="compare-view-title"
    >
      <header className="compare-dialog-head">
        <div>
          <span className="compare-eyebrow">图片对比</span>
          <h2 id="compare-view-title">观察两张画面的差异</h2>
          <p>
            {BASE_LABEL} · {formatRatio(ratio)} · {sizeKey(base)} px <span className="compare-head-sep">/</span>{" "}
            {overlayLabel} · {sizeKey(selected)} px
          </p>
        </div>
        <button type="button" className="modal-close" onClick={onClose} aria-label="关闭图片对比">
          <X size={18} />
        </button>
      </header>

      <div className={`compare-viewport ${fullscreen ? "is-fullscreen" : ""}`}>
        <div
          ref={stageRef}
          className={`compare-stage compare-stage-${mode} ${fullscreen ? "is-fullscreen" : ""}`}
          style={stageStyle(base)}
          onPointerDown={startPan}
          onPointerMove={updatePan}
          onPointerUp={endPan}
          onPointerCancel={endPan}
          data-fit={fit}
          data-mode={mode}
        >
          {mode === "side-by-side" ? (
            <div className={`compare-side-grid is-fit-${fit}`}>
              <div className="compare-side-pane">
                <img
                  className="compare-view-image"
                  src={base.url}
                  alt={BASE_LABEL}
                  draggable={false}
                  style={imageStyle()}
                />
                <span className="compare-corner-label">{BASE_LABEL}</span>
              </div>
              <div className="compare-side-pane">
                <img
                  className="compare-view-image"
                  src={selected.url}
                  alt={selected.label}
                  draggable={false}
                  style={imageStyle()}
                />
                <span className="compare-corner-label">{overlayLabel}</span>
              </div>
            </div>
          ) : (
            <>
              <img
                className="compare-view-image compare-image-bottom"
                src={selected.url}
                alt={selected.label}
                draggable={false}
                style={imageStyle()}
              />
              <img
                className={`compare-view-image compare-image-top ${holding ? "is-hidden" : ""}`}
                src={base.url}
                alt={BASE_LABEL}
                draggable={false}
                style={clipping ? imageStyle({ clipPath: clip }) : imageStyle()}
              />
              {(mode === "horizontal" || mode === "vertical") && (
                <div
                  className={`compare-divider compare-divider-${mode === "horizontal" ? "vertical" : "horizontal"}`}
                  style={mode === "horizontal" ? { left: `${split}%` } : { top: `${split}%` }}
                  role="slider"
                  tabIndex={0}
                  aria-label={mode === "horizontal" ? "横向对比分割线" : "纵向对比分割线"}
                  aria-orientation={mode === "horizontal" ? "horizontal" : "vertical"}
                  aria-valuemin={splitBounds(mode).min}
                  aria-valuemax={splitBounds(mode).max}
                  aria-valuenow={Math.round(split)}
                  aria-valuetext={`${Math.round(split)}%`}
                  onPointerDown={handleSplitPointerDown}
                  onPointerMove={handleSplitPointerMove}
                  onPointerUp={endSplitDrag}
                  onPointerCancel={endSplitDrag}
                  onKeyDown={handleSplitKeyDown}
                >
                  <span className="compare-divider-handle">
                    {mode === "horizontal" ? <MoveHorizontal size={14} /> : <MoveVertical size={14} />}
                  </span>
                </div>
              )}
              {(mode === "horizontal" || mode === "vertical") && (
                <span className="compare-corner-label is-overlay-left">
                  {mode === "horizontal" ? "左侧：" : "上方："}
                  {BASE_LABEL}
                </span>
              )}
              {(mode === "horizontal" || mode === "vertical") && (
                <span className="compare-corner-label is-overlay-right">
                  {mode === "horizontal" ? "右侧：" : "下方："}
                  {overlayLabel}
                </span>
              )}
              {mode === "before-after" && (
                <>
                  <span className="compare-corner-label">上层：{BASE_LABEL}</span>
                  <button
                    type="button"
                    className={`compare-hold-button ${holding ? "is-holding" : ""}`}
                    onPointerDown={(event) => {
                      event.stopPropagation();
                      setHolding(true);
                    }}
                    onPointerUp={() => setHolding(false)}
                    onPointerCancel={() => setHolding(false)}
                    onPointerLeave={() => setHolding(false)}
                    onKeyDown={handleHoldKey}
                    onKeyUp={handleHoldKeyUp}
                    onBlur={() => setHolding(false)}
                    aria-pressed={holding}
                    aria-label={`按住查看底部图片：${selected.label}`}
                  >
                    <Layers2 size={14} />
                    {holding ? `${overlayLabel}（按住中）` : "按住查看底图"}
                  </button>
                </>
              )}
            </>
          )}
        </div>
      </div>

      <div className="compare-view-controls">
        <div className="compare-mode-tabs" role="tablist" aria-label="对比模式">
          {MODES.map(({ id, label, icon: Icon }) => (
            <button
              key={id}
              type="button"
              className={`compare-mode-tab ${mode === id ? "is-active" : ""}`}
              onClick={() => setMode(id)}
              role="tab"
              aria-selected={mode === id}
              title={MODES.find((entry) => entry.id === id)?.hint}
            >
              <Icon size={15} />
              {label}
            </button>
          ))}
        </div>
        <div className="compare-view-tools">
          {mode === "side-by-side" && (
            <div className="compare-fit-toggle" role="group" aria-label="对齐方式">
              <button
                type="button"
                className={`compare-fit-option ${fit === "height" ? "is-active" : ""}`}
                onClick={() => {
                  setFit("height");
                  resetView();
                }}
                aria-pressed={fit === "height"}
                style={{ maxWidth: halfWidth }}
              >
                等高
              </button>
              <button
                type="button"
                className={`compare-fit-option ${fit === "width" ? "is-active" : ""}`}
                onClick={() => {
                  setFit("width");
                  resetView();
                }}
                aria-pressed={fit === "width"}
              >
                等宽
              </button>
            </div>
          )}
          <label className="compare-zoom-control" htmlFor="compare-view-zoom">
            <span className="compare-zoom-label">
              <Crosshair size={13} />
              缩放
            </span>
            <input
              id="compare-view-zoom"
              type="range"
              min={MIN_ZOOM}
              max={MAX_ZOOM}
              step="0.01"
              value={zoom}
              onChange={(event) => setZoomLevel(Number(event.target.value))}
              aria-valuetext={`${Math.round(zoom * 100)}%`}
            />
            <span className="compare-zoom-value">{Math.round(zoom * 100)}%</span>
          </label>
          <button
            type="button"
            className="compare-icon-button"
            onClick={resetView}
            title="重置缩放、平移与分割线"
            aria-label="重置视图"
          >
            <RotateCcw size={14} />
          </button>
          <button
            type="button"
            className="compare-icon-button"
            onClick={() => setFullscreen((current) => !current)}
            aria-pressed={fullscreen}
            title={fullscreen ? "退出放大显示" : "放大显示"}
            aria-label={fullscreen ? "退出放大显示" : "放大显示"}
          >
            <Maximize2 size={14} />
          </button>
        </div>
      </div>
      <p className="compare-mode-hint">
        {fullscreen ? "已放大显示 · " : ""}
        {activeMode.hint}
        {mode === "before-after" ? "" : " 拖动画面同步平移，滚轮可缩放。"}
      </p>

      <footer className="compare-dialog-foot">
        <span className="compare-source-note">
          {BASE_LABEL} 与 {selected.cropped ? "裁剪后的" : ""}{overlayLabel}
        </span>
        <button type="button" className="button button-secondary" onClick={onBack}>
          重新选择
        </button>
        <button type="button" className="button button-primary" onClick={onClose}>
          <Check size={15} />
          完成对比
        </button>
      </footer>
    </div>
  );
}
