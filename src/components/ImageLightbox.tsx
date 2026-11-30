import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  AlertCircle,
  Check,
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
  const [copied, setCopied] = useState(false);
  const [favoriteBusy, setFavoriteBusy] = useState(false);
  const [zoomMode, setZoomMode] = useState<"fit" | "manual">("fit");
  const [manualZoom, setManualZoom] = useState(100);
  const [fitZoom, setFitZoom] = useState(100);
  const [imageFailed, setImageFailed] = useState(false);
  const zoom = zoomMode === "fit" ? fitZoom : manualZoom;

  const setZoom = (value: number) => {
    setZoomMode("manual");
    setManualZoom(clampZoom(value));
  };

  useLayoutEffect(() => {
    setZoomMode("fit");
    setManualZoom(100);
    setImageFailed(false);
  }, [image.id]);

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

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        onClose();
      } else if (event.key === "ArrowLeft" && canGoPrev) {
        onPrev();
      } else if (event.key === "ArrowRight" && canGoNext) {
        onNext();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
      previousFocus?.focus?.();
    };
  }, [onClose, onPrev, onNext, canGoPrev, canGoNext]);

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
            className="lightbox-zoom-viewport"
            ref={viewportRef}
            tabIndex={0}
            role="group"
            aria-label="图片预览区域，可使用方向键滚动"
          >
            <div className="lightbox-zoom-canvas">
              {imageFailed ? (
                <div className="lightbox-image-error" role="status">
                  <AlertCircle size={23} />
                  <span>原图加载失败</span>
                </div>
              ) : (
                <img
                  className="lightbox-image"
                  src={image.url}
                  alt={`生成结果：${image.prompt}`}
                  style={{ width: `${Math.max(1, Math.round((image.width * zoom) / 100))}px` }}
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
            <span className="lightbox-zoom-value" aria-live="polite">
              {Math.round(zoom)}%
            </span>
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
