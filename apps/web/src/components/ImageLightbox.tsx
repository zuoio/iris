import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type PointerEvent as ReactPointerEvent,
} from "react";
import { createPortal } from "react-dom";
import {
  AlertCircle,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Copy,
  Download,
  Loader2,
  Star,
  Trash2,
  X,
  ZoomIn,
  ZoomOut,
} from "lucide-react";
import { getRatio } from "../../shared/constants";
import type { AppConfig, ImageRecord } from "../../shared/types";
import {
  copyText,
  downloadName,
  formatBytes,
  formatDimensions,
  formatFullDate,
  getModelLabel,
  getProviderName,
  getQualityLabel,
} from "../lib/format";

interface ImageLightboxProps {
  image: ImageRecord;
  index: number;
  total: number;
  config: AppConfig;
  canGoPrev: boolean;
  canGoNext: boolean;
  onPrev: () => void;
  onNext: () => void;
  onClose: () => void;
  onFavorite: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onDelete?: (image: ImageRecord) => void;
  notify: (message: string, tone?: "success" | "error" | "info") => void;
}

const MIN_ZOOM = 10;
const MAX_ZOOM = 500;
const ZOOM_STEP = 25;
const ZOOM_PRESETS = [10, 25, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500];

function clampZoom(value: number): number {
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, Math.round(value)));
}

export function ImageLightbox({
  image,
  index,
  total,
  config,
  canGoPrev,
  canGoNext,
  onPrev,
  onNext,
  onClose,
  onFavorite,
  onDelete,
  notify,
}: ImageLightboxProps) {
  const closeRef = useRef<HTMLButtonElement>(null);
  const viewportRef = useRef<HTMLDivElement>(null);
  const imageRef = useRef<HTMLImageElement>(null);
  const zoomMenuRef = useRef<HTMLDivElement>(null);
  const zoomTriggerRef = useRef<HTMLButtonElement>(null);
  const dragRef = useRef<{
    pointerId: number;
    startX: number;
    startY: number;
    scrollLeft: number;
    scrollTop: number;
  } | null>(null);
  const pendingZoomAnchorRef = useRef<{
    xRatio: number;
    yRatio: number;
    clientX: number;
    clientY: number;
  } | null>(null);
  const [copied, setCopied] = useState(false);
  const [favoriteBusy, setFavoriteBusy] = useState(false);
  const [zoomMode, setZoomMode] = useState<"fit" | "manual">("fit");
  const [manualZoom, setManualZoom] = useState(100);
  const [fitZoom, setFitZoom] = useState(100);
  const [imageFailed, setImageFailed] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [canPan, setCanPan] = useState(false);
  const [zoomMenuOpen, setZoomMenuOpen] = useState(false);
  const zoom = zoomMode === "fit" ? fitZoom : manualZoom;
  const zoomRef = useRef(zoom);
  zoomRef.current = zoom;
  const zoomPercent = Math.round(zoom);
  const zoomPresets = [...new Set([...ZOOM_PRESETS, zoomPercent])].sort((a, b) => a - b);

  const setZoom = (value: number) => {
    setZoomMode("manual");
    setManualZoom(clampZoom(value));
  };

  useLayoutEffect(() => {
    setZoomMode("fit");
    setManualZoom(100);
    setImageFailed(false);
    setZoomMenuOpen(false);
    pendingZoomAnchorRef.current = null;
    dragRef.current = null;
    setDragging(false);
  }, [image.id]);

  useEffect(() => {
    if (!zoomMenuOpen) return;
    const handlePointerDown = (event: PointerEvent) => {
      if (zoomMenuRef.current?.contains(event.target as Node)) return;
      setZoomMenuOpen(false);
    };
    document.addEventListener("pointerdown", handlePointerDown);
    return () => document.removeEventListener("pointerdown", handlePointerDown);
  }, [zoomMenuOpen]);

  useEffect(() => {
    const viewport = viewportRef.current;
    if (!viewport) return;

    const updateCanPan = () => {
      setCanPan(
        viewport.scrollWidth > viewport.clientWidth + 1 ||
          viewport.scrollHeight > viewport.clientHeight + 1,
      );
    };
    updateCanPan();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(updateCanPan);
    observer.observe(viewport);
    return () => observer.disconnect();
  }, [zoom, image.id]);

  useLayoutEffect(() => {
    const anchor = pendingZoomAnchorRef.current;
    if (!anchor) return;
    pendingZoomAnchorRef.current = null;
    const viewport = viewportRef.current;
    const img = imageRef.current;
    if (!viewport || !img) return;
    const rect = img.getBoundingClientRect();
    const targetX = rect.left + anchor.xRatio * rect.width;
    const targetY = rect.top + anchor.yRatio * rect.height;
    viewport.scrollLeft += targetX - anchor.clientX;
    viewport.scrollTop += targetY - anchor.clientY;
  }, [zoom]);

  useEffect(() => {
    const viewport = viewportRef.current;
    if (!viewport) return;

    const handleWheel = (event: WheelEvent) => {
      if (!event.deltaY) return;
      event.preventDefault();
      const factor = Math.exp(-event.deltaY * 0.0012);
      const next = clampZoom(zoomRef.current * factor);
      if (next === Math.round(zoomRef.current)) return;

      const img = imageRef.current;
      if (img) {
        const rect = img.getBoundingClientRect();
        const insideImage =
          event.clientX >= rect.left &&
          event.clientX <= rect.right &&
          event.clientY >= rect.top &&
          event.clientY <= rect.bottom;
        pendingZoomAnchorRef.current = insideImage
          ? {
              xRatio: (event.clientX - rect.left) / rect.width,
              yRatio: (event.clientY - rect.top) / rect.height,
              clientX: event.clientX,
              clientY: event.clientY,
            }
          : null;
      }

      setZoomMode("manual");
      // Track the value immediately so rapid wheel events accumulate before
      // React commits the next render.
      zoomRef.current = next;
      setManualZoom(next);
    };

    viewport.addEventListener("wheel", handleWheel, { passive: false });
    return () => viewport.removeEventListener("wheel", handleWheel);
  }, []);

  const handlePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0 || event.pointerType !== "mouse" || !canPan) return;
    const viewport = viewportRef.current;
    if (!viewport) return;
    event.preventDefault();
    dragRef.current = {
      pointerId: event.pointerId,
      startX: event.clientX,
      startY: event.clientY,
      scrollLeft: viewport.scrollLeft,
      scrollTop: viewport.scrollTop,
    };
    try {
      viewport.setPointerCapture(event.pointerId);
    } catch {
      // The pointer may already be gone; drag tracking above still works.
    }
    setDragging(true);
  };

  const handlePointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current;
    const viewport = viewportRef.current;
    if (!drag || !viewport || event.pointerId !== drag.pointerId) return;
    event.preventDefault();
    viewport.scrollLeft = drag.scrollLeft - (event.clientX - drag.startX);
    viewport.scrollTop = drag.scrollTop - (event.clientY - drag.startY);
  };

  const endDrag = () => {
    const drag = dragRef.current;
    const viewport = viewportRef.current;
    if (!drag) return;
    try {
      if (viewport?.hasPointerCapture(drag.pointerId)) {
        viewport.releasePointerCapture(drag.pointerId);
      }
    } catch {
      // Releasing a pointer that already ended is harmless.
    }
    dragRef.current = null;
    setDragging(false);
  };

  useLayoutEffect(() => {
    const viewport = viewportRef.current;
    if (!viewport) return;

    const updateFit = () => {
      const rect = viewport.getBoundingClientRect();
      if (rect.width <= 0 || rect.height <= 0) return;
      // Leave room for the prev/next arrows, the top meta line and the zoom bar.
      const availableWidth = Math.max(1, rect.width - (rect.width < 640 ? 92 : 140));
      const availableHeight = Math.max(1, rect.height - (rect.height < 420 ? 104 : 132));
      const scale = Math.min(
        availableWidth / Math.max(1, image.width),
        availableHeight / Math.max(1, image.height),
        1,
      );
      setFitZoom(clampZoom(scale * 100));
    };

    updateFit();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(updateFit);
    observer.observe(viewport);
    return () => observer.disconnect();
  }, [image.id, image.width, image.height]);

  useEffect(() => {
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const previousFocus = document.activeElement as HTMLElement | null;
    window.setTimeout(() => closeRef.current?.focus(), 20);
    return () => {
      document.body.style.overflow = previousOverflow;
      previousFocus?.focus?.();
    };
  }, []);

  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        if (zoomMenuOpen) {
          setZoomMenuOpen(false);
          zoomTriggerRef.current?.focus();
          return;
        }
        onClose();
      } else if (!zoomMenuOpen && event.key === "ArrowLeft" && canGoPrev) {
        onPrev();
      } else if (!zoomMenuOpen && event.key === "ArrowRight" && canGoNext) {
        onNext();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [onClose, onPrev, onNext, canGoPrev, canGoNext, zoomMenuOpen]);

  useEffect(() => {
    setCopied(false);
    setFavoriteBusy(false);
  }, [image.id]);

  const handleCopy = async () => {
    try {
      await copyText(image.prompt);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      notify("复制失败，请手动选择文本。", "error");
    }
  };

  const handleFavorite = async () => {
    if (favoriteBusy) return;
    setFavoriteBusy(true);
    const next = !image.favorite;
    try {
      await onFavorite(image, next);
      notify(next ? "已加入收藏" : "已取消收藏", "success");
    } catch {
      notify("更新收藏状态失败。", "error");
    } finally {
      setFavoriteBusy(false);
    }
  };

  return createPortal(
    <div
      className="lightbox-layer"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div className="lightbox-dialog" role="dialog" aria-modal="true" aria-label="作品详情">
        <div className="lightbox-stage">
          <div className="lightbox-stage-top">
            <span className="lightbox-counter">
              {String(index + 1).padStart(2, "0")} / {String(total).padStart(2, "0")}
            </span>
            <span className="lightbox-stage-meta">
              {formatDimensions(image.width, image.height)} px
            </span>
          </div>

          <button
            type="button"
            className="lightbox-nav is-prev"
            onClick={onPrev}
            disabled={!canGoPrev}
            aria-label="上一张"
          >
            <ChevronLeft size={22} />
          </button>

          <div
            className={`lightbox-zoom-viewport ${canPan ? "is-pannable" : ""} ${dragging ? "is-dragging" : ""}`}
            ref={viewportRef}
            tabIndex={0}
            role="group"
            aria-label="图片预览区域，可使用方向键滚动"
            onPointerDown={handlePointerDown}
            onPointerMove={handlePointerMove}
            onPointerUp={endDrag}
            onPointerCancel={endDrag}
          >
            <div className="lightbox-zoom-canvas">
              {imageFailed ? (
                <div className="lightbox-image-error" role="status">
                  <AlertCircle size={23} />
                  <span>原图加载失败</span>
                </div>
              ) : (
                <img
                  ref={imageRef}
                  className="lightbox-image"
                  src={image.url}
                  alt={`生成结果：${image.prompt}`}
                  style={{ width: `${Math.max(1, Math.round((image.width * zoom) / 100))}px` }}
                  draggable={false}
                  onDragStart={(event) => event.preventDefault()}
                  onError={() => setImageFailed(true)}
                />
              )}
            </div>
          </div>

          <button
            type="button"
            className="lightbox-nav is-next"
            onClick={onNext}
            disabled={!canGoNext}
            aria-label="下一张"
          >
            <ChevronRight size={22} />
          </button>

          <div className="lightbox-zoom-bar" role="group" aria-label="图片缩放">
            <button
              type="button"
              className="lightbox-zoom-button"
              onClick={() => setZoom(zoom - ZOOM_STEP)}
              disabled={zoom <= MIN_ZOOM}
              aria-label="缩小"
              title="缩小"
            >
              <ZoomOut size={14} />
            </button>
            <input
              className="lightbox-zoom-slider"
              type="range"
              min={MIN_ZOOM}
              max={MAX_ZOOM}
              step={1}
              value={Math.round(zoom)}
              onChange={(event) => setZoom(Number(event.target.value))}
              aria-label="缩放比例"
            />
            <button
              type="button"
              className="lightbox-zoom-button"
              onClick={() => setZoom(zoom + ZOOM_STEP)}
              disabled={zoom >= MAX_ZOOM}
              aria-label="放大"
              title="放大"
            >
              <ZoomIn size={14} />
            </button>
            <div className="lightbox-zoom-select" ref={zoomMenuRef}>
              <button
                ref={zoomTriggerRef}
                type="button"
                className={`lightbox-zoom-trigger ${zoomMenuOpen ? "is-open" : ""}`}
                onClick={() => setZoomMenuOpen((open) => !open)}
                aria-haspopup="menu"
                aria-expanded={zoomMenuOpen}
                aria-label={`缩放比例，当前 ${zoomPercent}%`}
                title="选择缩放比例"
              >
                <span>{zoomPercent}%</span>
                <ChevronDown size={11} aria-hidden="true" />
              </button>
              {zoomMenuOpen && (
                <div className="lightbox-zoom-menu" role="menu" aria-label="缩放比例">
                  {zoomPresets.map((value) => {
                    const selected = value === zoomPercent;
                    return (
                      <button
                        key={value}
                        type="button"
                        role="menuitemradio"
                        aria-checked={selected}
                        className={`lightbox-zoom-option ${selected ? "is-selected" : ""}`}
                        onClick={() => {
                          setZoom(value);
                          setZoomMenuOpen(false);
                          zoomTriggerRef.current?.focus();
                        }}
                      >
                        <span>{value}%</span>
                        {selected && <Check size={12} aria-hidden="true" />}
                      </button>
                    );
                  })}
                </div>
              )}
            </div>
            <button
              type="button"
              className="lightbox-zoom-fit"
              onClick={() => setZoomMode("fit")}
              aria-pressed={zoomMode === "fit"}
              title="适应窗口"
            >
              适应
            </button>
          </div>
        </div>

        <aside className="lightbox-panel">
          <header className="lightbox-head">
            <div>
              <span className="eyebrow">ARTWORK</span>
              <h2>作品详情</h2>
            </div>
            <button
              ref={closeRef}
              type="button"
              className="lightbox-close"
              onClick={onClose}
              aria-label="关闭作品详情"
            >
              <X size={19} />
            </button>
          </header>

          <div className="lightbox-scroll">
            <div className="lightbox-date-row">
              <span>{formatFullDate(image.createdAt)}</span>
              <button
                type="button"
                className={`lightbox-favorite ${image.favorite ? "is-active" : ""}`}
                onClick={() => void handleFavorite()}
                disabled={favoriteBusy}
                aria-pressed={image.favorite}
              >
                {favoriteBusy ? (
                  <Loader2 size={15} className="spin" />
                ) : (
                  <Star size={15} fill={image.favorite ? "currentColor" : "none"} />
                )}
                {image.favorite ? "已收藏" : "收藏"}
              </button>
            </div>

            <div className="prompt-block">
              <div className="prompt-block-head">
                <span>提示词</span>
                <button type="button" className="copy-inline" onClick={() => void handleCopy()}>
                  {copied ? <Check size={13} /> : <Copy size={13} />}
                  {copied ? "已复制" : "复制"}
                </button>
              </div>
              <p>{image.prompt}</p>
            </div>

            {image.references.length > 0 && (
              <div className="lightbox-references">
                <div className="lightbox-block-label">参考图 · {image.references.length}</div>
                <div className="lightbox-reference-grid">
                  {image.references.map((reference) => (
                    <a
                      key={reference.id}
                      href={reference.url}
                      target="_blank"
                      rel="noreferrer"
                      title={reference.originalName ?? "参考图"}
                    >
                      <img src={reference.url} alt={reference.originalName ?? "参考图"} loading="lazy" />
                    </a>
                  ))}
                </div>
              </div>
            )}

            <dl className="detail-grid">
              <div>
                <dt>供应商</dt>
                <dd>{getProviderName(config, image.providerId, image.providerName)}</dd>
              </div>
              <div>
                <dt>模型</dt>
                <dd>{getModelLabel(config, image.providerId, image.model)}</dd>
              </div>
              <div>
                <dt>尺寸</dt>
                <dd>{formatDimensions(image.width, image.height)} px</dd>
              </div>
              <div>
                <dt>比例</dt>
                <dd>{getRatio(image.ratio).label}</dd>
              </div>
              <div>
                <dt>质量</dt>
                <dd>{getQualityLabel(image.quality)}</dd>
              </div>
              <div>
                <dt>文件</dt>
                <dd>
                  {image.mimeType.replace("image/", "").toUpperCase()} · {formatBytes(image.bytes)}
                </dd>
              </div>
              <div>
                <dt>辨识码</dt>
                <dd className="detail-id">{image.id.slice(0, 8).toUpperCase()}</dd>
              </div>
            </dl>
          </div>

          <footer className="lightbox-foot">
            <a className="button button-primary lightbox-download" href={image.url} download={downloadName(image)}>
              <Download size={15} />
              下载图片
            </a>
            {onDelete && (
              <button
                type="button"
                className="button button-quiet-danger"
                onClick={() => onDelete(image)}
                aria-label="删除作品"
              >
                <Trash2 size={15} />
                删除
              </button>
            )}
          </footer>
        </aside>
      </div>
    </div>,
    document.body,
  );
}
