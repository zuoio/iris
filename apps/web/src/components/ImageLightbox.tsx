import { useEffect, useState } from "react";
import { Check, Copy, Download, Loader2, Star, Trash2 } from "lucide-react";
import { getRatio } from "../../shared/constants";
import type { AppConfig, ImageRecord } from "../../shared/types";
import { copyText, downloadName, formatBytes, formatDimensions, formatFullDate, getModelLabel, getProviderName, getQualityLabel } from "../lib/format";
import { ImageViewer } from "./ImageViewer";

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
  const [copied, setCopied] = useState(false);
  const [favoriteBusy, setFavoriteBusy] = useState(false);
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

  return (
    <ImageViewer image={{ id: image.id, url: image.url, alt: `生成结果：${image.prompt}`, width: image.width, height: image.height }}
      title="作品详情" eyebrow="ARTWORK" onClose={onClose}
      navigation={{ index, total, canGoPrev, canGoNext, onPrev, onNext }}
      actions={<>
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
      </>}>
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
    </ImageViewer>
  );
}
