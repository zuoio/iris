import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  Check,
  ChevronLeft,
  ChevronRight,
  Copy,
  Download,
  ExternalLink,
  Loader2,
  Star,
  Trash2,
  X,
} from "lucide-react";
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
  onDelete: (image: ImageRecord) => void;
  notify: (message: string, tone?: "success" | "error" | "info") => void;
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
  const [copied, setCopied] = useState(false);
  const [favoriteBusy, setFavoriteBusy] = useState(false);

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
            <a className="lightbox-open-link" href={image.url} target="_blank" rel="noreferrer">
              打开原图 <ExternalLink size={13} />
            </a>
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

          <img className="lightbox-image" src={image.url} alt={`生成结果：${image.prompt}`} />

          <button
            type="button"
            className="lightbox-nav is-next"
            onClick={onNext}
            disabled={!canGoNext}
            aria-label="下一张"
          >
            <ChevronRight size={22} />
          </button>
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
                <dd>{image.ratio}</dd>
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
            <button
              type="button"
              className="button button-quiet-danger"
              onClick={() => onDelete(image)}
              aria-label="删除作品"
            >
              <Trash2 size={15} />
              删除
            </button>
          </footer>
        </aside>
      </div>
    </div>,
    document.body,
  );
}
