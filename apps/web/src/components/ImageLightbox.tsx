import { useEffect, useRef, useState } from "react";
import { Check, Copy, Download, Loader2, Star, Trash2 } from "lucide-react";
import { getRatio } from "../../shared/constants";
import type { AppConfig, ImageReference, ImageRecord } from "../../shared/types";
import { copyText, downloadName, errorMessage, extensionForMime, formatBytes, formatDimensions, formatFullDate, getModelLabel, getProviderName, getQualityLabel } from "../lib/format";
import { uploadReferences } from "../api";
import { ReferencePreview } from "./ReferencePreview";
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
  onReference?: (reference: ImageReference) => void;
  referenceFull?: boolean;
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
  onReference, referenceFull, onDelete,
  notify,
}: ImageLightboxProps) {
  const [preview, setPreview] = useState<number | null>(null);
  const [adding, setAdding] = useState(false);
  const pending = useRef<AbortController | null>(null);
  useEffect(() => {
    setAdding(false);
    return () => { pending.current?.abort(); pending.current = null; };
  }, [image.id]);
  const addReference = async () => {
    if (!onReference || pending.current) return;
    const controller = new AbortController();
    pending.current = controller;
    setAdding(true);
    try {
      const response = await fetch(image.url, { signal: controller.signal });
      if (!response.ok) throw new Error("无法读取作品，请刷新后重试。");
      const blob = await response.blob();
      if (blob.size > config.maxUploadMb * 1024 * 1024) throw new Error("作品超过参考图大小限制，请先压缩。");
      const file = new File([blob], `iris-${image.id.slice(0, 8)}.${extensionForMime(image.mimeType)}`, { type: image.mimeType });
      const { references } = await uploadReferences([file]);
      if (!references[0]) throw new Error("参考图准备失败，请重试。");
      if (!controller.signal.aborted) onReference(references[0]);
    } catch (error) {
      if (!controller.signal.aborted) notify(errorMessage(error), "error");
    } finally {
      if (pending.current === controller) { pending.current = null; setAdding(false); }
    }
  };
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

  if (preview !== null) return <ReferencePreview items={image.references.map((ref) => ({ ...ref, name: ref.originalName ?? "参考图" }))}
    index={preview} onChange={setPreview} onClose={() => setPreview(null)} backLabel="返回作品" />;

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
      {onReference && <button type="button" className="button button-secondary" disabled={adding || referenceFull} onClick={() => void addReference()}>
        {referenceFull ? "参考图已满，请先移除一张" : adding ? "正在准备参考图…" : "用作参考图"}
      </button>}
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
            {image.references.map((reference, position) => (
              <button type="button"
                key={reference.id}
                onClick={() => setPreview(position)}
                title={reference.originalName ?? "参考图"}
              >
                <img src={reference.url} alt={reference.originalName ?? "参考图"} loading="lazy" />
              </button>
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
