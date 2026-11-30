import {
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
} from "react";
import {
  AlertCircle,
  ArrowUpRight,
  ChevronDown,
  ChevronUp,
  Copy,
  Download,
  ImagePlus,
  Loader2,
  RefreshCw,
  RotateCcw,
  Star,
} from "lucide-react";
import { computeSize, getRatio } from "../../shared/constants";
import type { AppConfig, ImageRecord, ImageReference } from "../../shared/types";
import {
  copyText,
  downloadName,
  errorMessage,
  extensionForMime,
  formatDimensions,
  formatRelativeTime,
  getModelLabel,
  getProviderName,
  getQualityLabel,
} from "../lib/format";
import { createLocalId } from "../lib/storage";
import type {
  ChatAssistantMessage,
  ChatResultItem,
  ChatSession,
  ChatUserMessage,
  DraftAttachment,
  GenerationSettings,
  ToastTone,
} from "../types";
import { uploadReferences } from "../api";
import { BrandMark } from "./BrandMark";
import { Composer } from "./Composer";
import { ImageLightbox } from "./ImageLightbox";

interface ChatViewProps {
  session: ChatSession;
  config: AppConfig;
  settings: GenerationSettings;
  isGenerating: boolean;
  onSettingsChange: (settings: GenerationSettings) => void;
  onGenerate: (
    prompt: string,
    references: ImageReference[],
    settings: GenerationSettings,
  ) => void;
  onRetry: (sessionId: string, assistantId: string, itemId?: string) => void;
  onToggleFavorite: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onOpenProviders: () => void;
  notify: (message: string, tone?: ToastTone) => void;
}

interface PromptPreset {
  label: string;
  description: string;
  prompt: string;
}

const PROMPT_PRESETS: PromptPreset[] = [
  {
    label: "电影氛围",
    description: "雾中的湖畔木屋",
    prompt:
      "清晨薄雾中的湖边木屋，光线从松林间缓慢穿入，低饱和冷色调，35mm 胶片质感，电影静帧，细腻的空气透视",
  },
  {
    label: "产品摄影",
    description: "香水与石材",
    prompt:
      "一瓶木质调香水安静地放在浅米色石材上，清晨侧光，极简产品摄影，柔和阴影，高级哑光质感，干净背景",
  },
  {
    label: "角色设定",
    description: "未来城市信使",
    prompt:
      "一位穿着银灰色风衣的未来城市信使，全身角色设定，冷静的站姿，干净浅灰背景，高级时装概念设计，细节清晰",
  },
  {
    label: "室内空间",
    description: "日式茶室一隅",
    prompt:
      "安静的日式茶室，和纸窗透入柔和晨光，原木与亚麻材质，一杯热茶，留白构图，极简建筑摄影，克制而温暖",
  },
];

const ALLOWED_TYPES = new Set([
  "image/png",
  "image/jpeg",
  "image/jpg",
  "image/webp",
  "image/gif",
]);

const SINGLE_RESULT_MAX_WIDTH = 476;
const GENERATING_MAX_WIDTH = 406;

function displayWidthForAspect(aspect: number, maxWidth: number): number {
  const viewportHeight = typeof window === "undefined" ? 900 : window.innerHeight;
  // Keep results at roughly 70% of the previous height budget, capped for tall windows.
  const maxMediaHeight = Math.min(
    420,
    Math.max(200, Math.round((viewportHeight - 350) * 0.7)),
  );
  return Math.max(180, Math.min(maxWidth, Math.round(maxMediaHeight * aspect)));
}

function useElapsedSeconds(iso: string): number {
  const [elapsed, setElapsed] = useState(() =>
    Math.max(0, Math.floor((Date.now() - Date.parse(iso)) / 1000)),
  );
  useEffect(() => {
    const timer = window.setInterval(() => {
      setElapsed(Math.max(0, Math.floor((Date.now() - Date.parse(iso)) / 1000)));
    }, 1000);
    return () => window.clearInterval(timer);
  }, [iso]);
  return elapsed;
}

function getBatchPositionLabel(message: ChatAssistantMessage): string | null {
  if (!message.batchSize || message.batchSize <= 1) return null;
  return `第 ${message.batchIndex ?? 1}/${message.batchSize} 张`;
}

function buildAssistantModelLabel(
  config: AppConfig,
  message: ChatAssistantMessage,
): string {
  const providerName =
    message.providerName ??
    (message.request.providerId
      ? getProviderName(config, message.request.providerId)
      : "");
  const modelLabel = getModelLabel(
    config,
    message.request.providerId,
    message.request.model,
  );
  return providerName ? `${providerName} · ${modelLabel}` : modelLabel;
}

function UserMessage({
  message,
  notify,
  onReuse,
}: {
  message: ChatUserMessage;
  notify: (message: string, tone?: ToastTone) => void;
  onReuse: () => void;
}) {
  const [expanded, setExpanded] = useState(false);
  const [overflowing, setOverflowing] = useState(false);
  const bubbleRef = useRef<HTMLDivElement>(null);

  const handleCopy = async () => {
    try {
      await copyText(message.text);
      notify("提示词已复制", "success");
    } catch {
      notify("复制失败，请手动选择文本。", "error");
    }
  };

  // Measure while collapsed: only then does the clamped height expose extra content.
  useLayoutEffect(() => {
    const bubble = bubbleRef.current;
    if (!bubble || expanded) return;

    const measure = () => {
      setOverflowing(bubble.scrollHeight > bubble.clientHeight + 1);
    };
    measure();

    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(measure);
    observer.observe(bubble);
    return () => observer.disconnect();
  }, [message.text, expanded]);

  return (
    <div className="message message-user">
      {message.references.length > 0 && (
        <div className="user-references" aria-label="本次参考图">
          {message.references.map((reference) => (
            <a
              key={reference.id}
              className="user-reference"
              href={reference.url}
              target="_blank"
              rel="noreferrer"
              title={reference.originalName ?? "参考图"}
            >
              <img src={reference.url} alt={reference.originalName ?? "参考图"} loading="lazy" />
            </a>
          ))}
        </div>
      )}
      <div
        ref={bubbleRef}
        className={`user-bubble ${expanded ? "is-expanded" : "is-collapsed"}${overflowing ? " has-overflow" : ""}`}
      >
        {message.text}
      </div>
      <div className="user-meta">
        {message.references.length > 0 && <span>{message.references.length} 张参考图</span>}
        <span>{formatRelativeTime(message.createdAt)}</span>
        <div className="user-message-actions">
          <button
            type="button"
            className="user-message-action"
            onClick={() => void handleCopy()}
            aria-label="复制提示词"
            title="复制提示词"
          >
            <Copy size={11} aria-hidden="true" />
            <span>复制</span>
          </button>
          <button
            type="button"
            className="user-message-action"
            onClick={onReuse}
            aria-label="重置为这条消息的提示词和参考图"
            title="将提示词和参考图填入输入框"
          >
            <RotateCcw size={11} aria-hidden="true" />
            <span>重置</span>
          </button>
        </div>
        {overflowing && (
          <button
            type="button"
            className="user-expand"
            aria-expanded={expanded}
            onClick={() => setExpanded((current) => !current)}
          >
            {expanded ? "收起" : "显示更多"}
            {expanded ? (
              <ChevronUp size={11} aria-hidden="true" />
            ) : (
              <ChevronDown size={11} aria-hidden="true" />
            )}
          </button>
        )}
      </div>
    </div>
  );
}

function ImageActions({
  image,
  favoriteBusy,
  referenceBusy,
  onFavorite,
  onUseAsReference,
  onCopyPrompt,
}: {
  image: ImageRecord;
  favoriteBusy: boolean;
  referenceBusy: boolean;
  onFavorite: () => void;
  onUseAsReference: () => void;
  onCopyPrompt: () => void;
}) {
  return (
    <div className="result-actions">
      <div className="result-meta">
        <span>{getRatio(image.ratio).label}</span>
        <span className="meta-separator">·</span>
        <span>{formatDimensions(image.width, image.height)} px</span>
        <span className="meta-separator">·</span>
        <span>{getQualityLabel(image.quality)}</span>
      </div>
      <div className="result-action-buttons">
        <button
          type="button"
          className={`image-action ${image.favorite ? "is-active" : ""}`}
          onClick={onFavorite}
          disabled={favoriteBusy}
          aria-label={image.favorite ? "取消收藏" : "收藏作品"}
          title={image.favorite ? "取消收藏" : "收藏作品"}
        >
          {favoriteBusy ? <Loader2 size={16} className="spin" /> : <Star size={16} fill={image.favorite ? "currentColor" : "none"} />}
        </button>
        <a
          className="image-action"
          href={image.url}
          download={downloadName(image)}
          aria-label="下载图片"
          title="下载图片"
        >
          <Download size={16} />
        </a>
        <button
          type="button"
          className="image-action"
          onClick={onUseAsReference}
          disabled={referenceBusy}
          aria-label="用作参考图"
          title="用作参考图"
        >
          {referenceBusy ? <Loader2 size={16} className="spin" /> : <ImagePlus size={16} />}
        </button>
        <button
          type="button"
          className="image-action"
          onClick={onCopyPrompt}
          aria-label="复制提示词"
          title="复制提示词"
        >
          <Copy size={16} />
        </button>
      </div>
    </div>
  );
}

function ResultImage({
  image,
  onMediaLoad,
  onPreview,
  fixedHeight = false,
  maxWidth = SINGLE_RESULT_MAX_WIDTH,
}: {
  image: ImageRecord;
  onMediaLoad: () => void;
  onPreview: () => void;
  /** Batch cells keep a shared height while the width follows the real aspect ratio. */
  fixedHeight?: boolean;
  maxWidth?: number;
}) {
  const [loaded, setLoaded] = useState(false);
  const [failed, setFailed] = useState(false);
  const aspect = image.width / image.height;
  const style = (fixedHeight
    ? {
        width: `calc(var(--batch-media-height) * ${aspect})`,
        height: "var(--batch-media-height)",
        maxWidth: "100%",
        aspectRatio: `${image.width} / ${image.height}`,
      }
    : {
        width: "100%",
        maxWidth: `${displayWidthForAspect(aspect, maxWidth)}px`,
        aspectRatio: `${image.width} / ${image.height}`,
      }) as CSSProperties;

  if (failed) {
    return (
      <div className="result-media result-media-failed" style={style}>
        <AlertCircle size={22} />
        <span>图片加载失败</span>
        <button type="button" className="result-media-retry" onClick={onPreview}>
          尝试预览原图
        </button>
      </div>
    );
  }

  return (
    <button
      type="button"
      className={`result-media ${loaded ? "is-loaded" : "is-loading"}`}
      style={style}
      onClick={onPreview}
      aria-label={`查看原图：${image.prompt.slice(0, 48)}`}
      title="查看原图"
    >
      {!loaded && <span className="media-shimmer" />}
      <img
        src={image.url}
        alt={`生成结果：${image.prompt}`}
        onLoad={() => {
          setLoaded(true);
          onMediaLoad();
        }}
        onError={() => setFailed(true)}
      />
      <span className="media-open-hint">
        查看原图 <ArrowUpRight size={13} />
      </span>
    </button>
  );
}

function GeneratingMessage({
  message,
  modelLabel,
}: {
  message: ChatAssistantMessage;
  modelLabel: string;
}) {
  const { width, height } = computeSize(message.request.ratio, message.request.resolution);
  const seconds = useElapsedSeconds(message.createdAt);
  const batchLabel = getBatchPositionLabel(message);
  const aspect = width / height;
  const maxWidth = displayWidthForAspect(aspect, GENERATING_MAX_WIDTH);
  const caption =
    message.request.ratio === "auto"
      ? "自动 · 由模型决定"
      : `${getRatio(message.request.ratio).label} · ${width} × ${height}`;

  return (
    <div className="message message-assistant">
      <div className="assistant-message-head">
        <BrandMark size={23} />
        <span className="assistant-name">Iris</span>
        <span className="assistant-model-pill" title={modelLabel}>{modelLabel}</span>
        <span className="assistant-time">{formatRelativeTime(message.createdAt)}</span>
      </div>
      <div
        className="generation-placeholder"
        style={{ maxWidth: `${maxWidth}px`, aspectRatio: `${width} / ${height}` }}
      >
        <span className="generation-glow" />
        <div className="generation-status" role="status" aria-label="正在生成图像">
          <Loader2 size={17} className="spin" />
          <span>正在显影</span>
          <span className="generation-seconds" aria-hidden="true">
            {seconds}s
          </span>
        </div>
        <span className="generation-caption" aria-hidden="true">
          {caption}
        </span>
        {batchLabel && (
          <span className="assistant-batch-pill generation-batch-pill">{batchLabel}</span>
        )}
      </div>
    </div>
  );
}

function BatchGeneratingCell({
  message,
  item,
  single,
}: {
  message: ChatAssistantMessage;
  item: ChatResultItem;
  single: boolean;
}) {
  const { width, height } = computeSize(message.request.ratio, message.request.resolution);
  // Item timestamps survive session switches and remounts; old records fall back
  // to the assistant message time.
  const seconds = useElapsedSeconds(item.startedAt ?? message.createdAt);
  const aspect = width / height;
  const caption =
    message.request.ratio === "auto"
      ? "自动 · 由模型决定"
      : `${getRatio(message.request.ratio).label} · ${width} × ${height}`;
  const style: CSSProperties = single
    ? {
        width: "100%",
        maxWidth: `${displayWidthForAspect(aspect, GENERATING_MAX_WIDTH)}px`,
        aspectRatio: `${width} / ${height}`,
      }
    : {
        width: `calc(var(--batch-media-height) * ${aspect})`,
        height: "var(--batch-media-height)",
        maxWidth: "100%",
        aspectRatio: `${width} / ${height}`,
      };

  return (
    <div className="batch-result-cell">
      <div className="generation-placeholder batch-generation-placeholder" style={style}>
        <span className="generation-glow" />
        <div className="generation-status" role="status" aria-label="正在生成图像">
          <Loader2 size={17} className="spin" />
          <span>正在显影</span>
          <span className="generation-seconds" aria-hidden="true">
            {seconds}s
          </span>
        </div>
        <span className="generation-caption" aria-hidden="true">
          {caption}
        </span>
      </div>
    </div>
  );
}

function BatchErrorCell({
  error,
  onRetry,
}: {
  error?: { message: string; detail?: string };
  onRetry: () => void;
}) {
  return (
    <div className="batch-result-cell batch-result-cell-error">
      <div className="result-error batch-result-error">
        <span className="result-error-icon">
          <AlertCircle size={18} strokeWidth={1.8} />
        </span>
        <div className="result-error-copy">
          <strong>这张画面没有生成成功</strong>
          <p>{error?.message ?? "发生未知错误，请重新尝试。"}</p>
          {error?.detail && (
            <details className="error-details">
              <summary>查看服务详情</summary>
              <p>{error.detail}</p>
            </details>
          )}
        </div>
        <button
          type="button"
          className="button button-secondary retry-button"
          onClick={onRetry}
        >
          <RefreshCw size={14} />
          重新生成
        </button>
      </div>
    </div>
  );
}

function BatchDoneCell({
  image,
  prompt,
  single,
  onToggleFavorite,
  onUseAsReference,
  onPreview,
  notify,
  onMediaLoad,
}: {
  image: ImageRecord;
  prompt: string;
  single: boolean;
  onToggleFavorite: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onUseAsReference: (image: ImageRecord) => Promise<void>;
  onPreview: (image: ImageRecord) => void;
  notify: (message: string, tone?: ToastTone) => void;
  onMediaLoad: () => void;
}) {
  const [favoriteBusy, setFavoriteBusy] = useState(false);
  const [referenceBusy, setReferenceBusy] = useState(false);

  const handleFavorite = async () => {
    if (favoriteBusy) return;
    setFavoriteBusy(true);
    try {
      const next = !image.favorite;
      await onToggleFavorite(image, next);
      notify(next ? "已加入收藏" : "已取消收藏", "success");
    } catch (error) {
      notify(errorMessage(error), "error");
    } finally {
      setFavoriteBusy(false);
    }
  };

  const handleUseReference = async () => {
    if (referenceBusy) return;
    setReferenceBusy(true);
    try {
      await onUseAsReference(image);
    } catch (error) {
      notify(errorMessage(error), "error");
    } finally {
      setReferenceBusy(false);
    }
  };

  const handleCopyPrompt = async () => {
    try {
      await copyText(prompt);
      notify("提示词已复制", "success");
    } catch {
      notify("复制失败，请手动选择文本。", "error");
    }
  };

  return (
    <div className="batch-result-cell">
      <ResultImage
        image={image}
        onMediaLoad={onMediaLoad}
        onPreview={() => onPreview(image)}
        fixedHeight={!single}
        maxWidth={SINGLE_RESULT_MAX_WIDTH}
      />
      <div className="result-content">
        <ImageActions
          image={image}
          favoriteBusy={favoriteBusy}
          referenceBusy={referenceBusy}
          onFavorite={() => void handleFavorite()}
          onUseAsReference={() => void handleUseReference()}
          onCopyPrompt={() => void handleCopyPrompt()}
        />
      </div>
    </div>
  );
}

function GroupedAssistantMessage({
  message,
  items,
  modelLabel,
  onRetry,
  onToggleFavorite,
  onUseAsReference,
  onPreview,
  notify,
  onMediaLoad,
}: {
  message: ChatAssistantMessage;
  items: ChatResultItem[];
  modelLabel: string;
  onRetry: (itemId: string) => void;
  onToggleFavorite: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onUseAsReference: (image: ImageRecord) => Promise<void>;
  onPreview: (image: ImageRecord) => void;
  notify: (message: string, tone?: ToastTone) => void;
  onMediaLoad: () => void;
}) {
  const single = items.length === 1;

  return (
    <div className="message message-assistant">
      <div className="assistant-message-head">
        <BrandMark size={23} />
        <span className="assistant-name">Iris</span>
        <span className="assistant-model-pill" title={modelLabel}>
          {modelLabel}
        </span>
        {items.length > 1 && (
          <span className="assistant-count-pill">共 {items.length} 张</span>
        )}
        <span className="assistant-time">{formatRelativeTime(message.createdAt)}</span>
      </div>

      <div className={`batch-result-grid ${single ? "is-single" : ""}`}>
        {items.map((item) => {
          if (item.status === "generating") {
            return (
              <BatchGeneratingCell
                key={item.id}
                message={message}
                item={item}
                single={single}
              />
            );
          }
          if (item.status === "done" && item.image) {
            return (
              <BatchDoneCell
                key={item.id}
                image={item.image}
                prompt={message.request.prompt}
                single={single}
                onToggleFavorite={onToggleFavorite}
                onUseAsReference={onUseAsReference}
                onPreview={onPreview}
                notify={notify}
                onMediaLoad={onMediaLoad}
              />
            );
          }
          return (
            <BatchErrorCell
              key={item.id}
              error={item.error}
              onRetry={() => onRetry(item.id)}
            />
          );
        })}
      </div>
    </div>
  );
}

function AssistantMessage({
  message,
  modelLabel,
  onRetry,
  onToggleFavorite,
  onUseAsReference,
  onPreview,
  notify,
  onMediaLoad,
}: {
  message: ChatAssistantMessage;
  modelLabel: string;
  onRetry: (itemId?: string) => void;
  onToggleFavorite: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onUseAsReference: (image: ImageRecord) => Promise<void>;
  onPreview: (image: ImageRecord) => void;
  notify: (message: string, tone?: ToastTone) => void;
  onMediaLoad: () => void;
}) {
  const [favoriteBusy, setFavoriteBusy] = useState(false);
  const [referenceBusy, setReferenceBusy] = useState(false);
  const batchLabel = getBatchPositionLabel(message);

  if (message.items && message.items.length > 0) {
    return (
      <GroupedAssistantMessage
        message={message}
        items={message.items}
        modelLabel={modelLabel}
        onRetry={onRetry}
        onToggleFavorite={onToggleFavorite}
        onUseAsReference={onUseAsReference}
        onPreview={onPreview}
        notify={notify}
        onMediaLoad={onMediaLoad}
      />
    );
  }

  if (message.status === "generating") {
    return <GeneratingMessage message={message} modelLabel={modelLabel} />;
  }

  const handleFavorite = async () => {
    if (!message.image || favoriteBusy) return;
    setFavoriteBusy(true);
    try {
      const next = !message.image.favorite;
      await onToggleFavorite(message.image, next);
      notify(next ? "已加入收藏" : "已取消收藏", "success");
    } catch (error) {
      notify(errorMessage(error), "error");
    } finally {
      setFavoriteBusy(false);
    }
  };

  const handleUseReference = async () => {
    if (!message.image || referenceBusy) return;
    setReferenceBusy(true);
    try {
      await onUseAsReference(message.image);
    } catch (error) {
      notify(errorMessage(error), "error");
    } finally {
      setReferenceBusy(false);
    }
  };

  const handleCopyPrompt = async () => {
    try {
      await copyText(message.request.prompt);
      notify("提示词已复制", "success");
    } catch {
      notify("复制失败，请手动选择文本。", "error");
    }
  };

  const resultImage = message.image;

  return (
    <div className="message message-assistant">
      <div className="assistant-message-head">
        <BrandMark size={23} />
        <span className="assistant-name">Iris</span>
        <span className="assistant-model-pill" title={modelLabel}>{modelLabel}</span>
        {batchLabel && <span className="assistant-batch-pill">{batchLabel}</span>}
        <span className="assistant-time">{formatRelativeTime(message.createdAt)}</span>
      </div>

      {message.status === "error" || !resultImage ? (
        <div className="result-error">
          <span className="result-error-icon">
            <AlertCircle size={19} strokeWidth={1.8} />
          </span>
          <div className="result-error-copy">
            <strong>这张画面没有生成成功</strong>
            <p>{message.error?.message ?? "发生未知错误，请重新尝试。"}</p>
            {message.error?.detail && (
              <details className="error-details">
                <summary>查看服务详情</summary>
                <p>{message.error.detail}</p>
              </details>
            )}
          </div>
          <button
            type="button"
            className="button button-secondary retry-button"
            onClick={() => onRetry()}
          >
            <RefreshCw size={14} />
            重新生成
          </button>
        </div>
      ) : (
        <>
          <ResultImage
            image={resultImage}
            onMediaLoad={onMediaLoad}
            onPreview={() => onPreview(resultImage)}
          />
          <div className="result-content" style={{ maxWidth: `${SINGLE_RESULT_MAX_WIDTH}px` }}>
            <ImageActions
              image={resultImage}
              favoriteBusy={favoriteBusy}
              referenceBusy={referenceBusy}
              onFavorite={() => void handleFavorite()}
              onUseAsReference={() => void handleUseReference()}
              onCopyPrompt={() => void handleCopyPrompt()}
            />
          </div>
        </>
      )}
    </div>
  );
}

export function ChatView({
  session,
  config,
  settings,
  isGenerating,
  onSettingsChange,
  onGenerate,
  onRetry,
  onToggleFavorite,
  onOpenProviders,
  notify,
}: ChatViewProps) {
  const [value, setValue] = useState("");
  const [attachments, setAttachments] = useState<DraftAttachment[]>([]);
  const [viewerImageId, setViewerImageId] = useState<string | null>(null);
  const inputRef = useRef<HTMLTextAreaElement>(null);
  const scrollRef = useRef<HTMLDivElement>(null);
  const bottomRef = useRef<HTMLDivElement>(null);
  const nearBottomRef = useRef(true);
  const previewUrlsRef = useRef<Set<string>>(new Set());
  const viewerImage = useMemo(() => {
    if (!viewerImageId) return null;
    for (const message of session.messages) {
      if (message.role !== "assistant") continue;
      if (message.image?.id === viewerImageId) return message.image;
      const item = message.items?.find((entry) => entry.image?.id === viewerImageId);
      if (item?.image) return item.image;
    }
    return null;
  }, [session.messages, viewerImageId]);
  const hasMessages = session.messages.length > 0;
  const lastMessage = session.messages[session.messages.length - 1];
  const lastAssistantStatus =
    lastMessage?.role === "assistant" ? lastMessage.status : undefined;
  const uploading = attachments.some((attachment) => attachment.status === "uploading");

  useEffect(() => {
    return () => {
      for (const url of previewUrlsRef.current) URL.revokeObjectURL(url);
      previewUrlsRef.current.clear();
    };
  }, []);

  useEffect(() => {
    if (!nearBottomRef.current) return;
    const behavior = lastAssistantStatus === "generating" ? "smooth" : "auto";
    bottomRef.current?.scrollIntoView({ behavior, block: "end" });
  }, [session.messages.length, lastAssistantStatus, lastMessage?.role]);

  const scrollToBottomIfNeeded = () => {
    if (nearBottomRef.current) {
      bottomRef.current?.scrollIntoView({ block: "end" });
    }
  };

  const removeAttachment = (localId: string) => {
    setAttachments((current) => {
      const target = current.find((attachment) => attachment.localId === localId);
      if (target?.previewUrl.startsWith("blob:")) {
        URL.revokeObjectURL(target.previewUrl);
        previewUrlsRef.current.delete(target.previewUrl);
      }
      return current.filter((attachment) => attachment.localId !== localId);
    });
  };

  const addFiles = async (files: File[]): Promise<boolean> => {
    const remaining = config.maxReferences - attachments.length;
    if (remaining <= 0) {
      notify(`最多添加 ${config.maxReferences} 张参考图。`, "error");
      return false;
    }

    const accepted: File[] = [];
    for (const file of files) {
      if (!ALLOWED_TYPES.has(file.type.toLowerCase())) {
        notify(`「${file.name}」格式不支持，请使用 PNG、JPG、WebP 或 GIF。`, "error");
        continue;
      }
      if (file.size > config.maxUploadMb * 1024 * 1024) {
        notify(`「${file.name}」超过 ${config.maxUploadMb}MB 限制。`, "error");
        continue;
      }
      if (accepted.length >= remaining) {
        notify(`最多添加 ${config.maxReferences} 张参考图。`, "error");
        break;
      }
      accepted.push(file);
    }

    if (accepted.length === 0) return false;

    const drafts: DraftAttachment[] = accepted.map((file) => {
      const previewUrl = URL.createObjectURL(file);
      previewUrlsRef.current.add(previewUrl);
      return {
        localId: createLocalId(),
        name: file.name,
        size: file.size,
        previewUrl,
        file,
        status: "uploading",
      };
    });

    setAttachments((current) => [...current, ...drafts]);

    for (const draft of drafts) {
      if (!draft.file) continue;
      try {
        const response = await uploadReferences([draft.file]);
        const reference = response.references[0];
        if (!reference) throw new Error("参考图上传失败。");
        const blobUrl = draft.previewUrl;
        setAttachments((current) =>
          current.map((attachment) =>
            attachment.localId === draft.localId
              ? {
                  ...attachment,
                  status: "ready",
                  reference,
                  previewUrl: reference.url,
                  file: undefined,
                }
              : attachment,
          ),
        );
        if (blobUrl.startsWith("blob:")) {
          URL.revokeObjectURL(blobUrl);
          previewUrlsRef.current.delete(blobUrl);
        }
      } catch (error) {
        setAttachments((current) =>
          current.map((attachment) =>
            attachment.localId === draft.localId
              ? {
                  ...attachment,
                  status: "error",
                  error: errorMessage(error),
                  file: undefined,
                }
              : attachment,
          ),
        );
        notify(`参考图上传失败：${errorMessage(error)}`, "error");
      }
    }

    return true;
  };

  const clearDraft = () => {
    for (const attachment of attachments) {
      if (attachment.previewUrl.startsWith("blob:")) {
        URL.revokeObjectURL(attachment.previewUrl);
        previewUrlsRef.current.delete(attachment.previewUrl);
      }
    }
    setAttachments([]);
    setValue("");
  };

  const handleReuseUserMessage = (message: ChatUserMessage) => {
    // Replace the current draft with the historical prompt and its already
    // uploaded references, so the composer can resend the exact same request.
    for (const attachment of attachments) {
      if (attachment.previewUrl.startsWith("blob:")) {
        URL.revokeObjectURL(attachment.previewUrl);
        previewUrlsRef.current.delete(attachment.previewUrl);
      }
    }
    const references = message.references.slice(0, config.maxReferences);
    const nextAttachments: DraftAttachment[] = references.map((reference) => ({
      localId: createLocalId(),
      name: reference.originalName ?? "参考图",
      size: 0,
      previewUrl: reference.url,
      status: "ready",
      reference,
    }));
    setAttachments(nextAttachments);
    setValue(message.text);
    notify(
      references.length > 0
        ? "已将提示词和参考图填入输入框"
        : "已将提示词填入输入框",
      "success",
    );
    window.setTimeout(() => inputRef.current?.focus(), 30);
  };

  const handleSubmit = () => {
    if (!value.trim() || uploading || isGenerating || !config.configured) return;
    if (attachments.some((attachment) => attachment.status === "error")) {
      notify("请先移除上传失败的参考图。", "error");
      return;
    }
    const references = attachments
      .filter((attachment) => attachment.status === "ready" && attachment.reference)
      .map((attachment) => attachment.reference as ImageReference);
    onGenerate(value.trim(), references, settings);
    clearDraft();
    window.setTimeout(() => inputRef.current?.focus(), 30);
  };

  const handleUseAsReference = async (image: ImageRecord) => {
    if (attachments.length >= config.maxReferences) {
      notify(`最多添加 ${config.maxReferences} 张参考图。`, "error");
      return;
    }
    const response = await fetch(image.url);
    if (!response.ok) throw new Error("无法读取这张作品，请稍后重试。");
    const blob = await response.blob();
    const ext = extensionForMime(image.mimeType);
    const file = new File([blob], `iris-${image.id.slice(0, 8)}.${ext}`, {
      type: image.mimeType,
    });
    const added = await addFiles([file]);
    if (added) {
      notify("已加入参考图，可以继续创作。", "success");
      inputRef.current?.focus();
    }
  };

  const usePreset = (preset: PromptPreset) => {
    setValue(preset.prompt);
    window.setTimeout(() => inputRef.current?.focus(), 20);
  };

  return (
    <section className="chat-view" aria-label="创作对话">
      <div
        className="chat-scroll"
        ref={scrollRef}
        onScroll={(event) => {
          const element = event.currentTarget;
          nearBottomRef.current = element.scrollHeight - element.scrollTop - element.clientHeight < 220;
        }}
      >
        {!hasMessages ? (
          <div className={`empty-state ${config.configured ? "" : "is-unconfigured"}`}>
            <div className="empty-kicker">
              <span className="empty-pulse" />
              AI IMAGE STUDIO
            </div>
            <h1>
              描述你脑海里的
              <br />
              <span className="display-serif">画面。</span>
            </h1>
            <p className="empty-intro">
              把场景、光线和质感讲给我听。也可以添加参考图，让结果更接近想象。
            </p>

            {!config.configured && (
              <button type="button" className="setup-notice" onClick={onOpenProviders}>
                <span className="setup-notice-mark">
                  <AlertCircle size={17} />
                </span>
                <span className="setup-notice-copy">
                  <strong>配置模型供应商</strong>
                  <small>添加图像 API 服务与模型后即可开始生成</small>
                </span>
                <ArrowUpRight size={16} />
              </button>
            )}

            <div className="preset-grid" aria-label="提示词灵感">
              {PROMPT_PRESETS.map((preset) => (
                <button
                  key={preset.label}
                  type="button"
                  className="preset-card"
                  onClick={() => usePreset(preset)}
                >
                  <span className="preset-card-top">
                    <span className="preset-label">{preset.label}</span>
                    <ArrowUpRight size={14} />
                  </span>
                  <span className="preset-description">{preset.description}</span>
                  <span className="preset-prompt">“{preset.prompt}”</span>
                </button>
              ))}
            </div>

            <div className="empty-footer">
              <span>文生图</span>
              <span className="empty-footer-dot" />
              <span>参考图编辑</span>
              <span className="empty-footer-dot" />
              <span>最高 4K</span>
            </div>
          </div>
        ) : (
          <div className="chat-thread">
            {session.messages.map((message) =>
              message.role === "user" ? (
                <UserMessage
                  key={message.id}
                  message={message}
                  notify={notify}
                  onReuse={() => handleReuseUserMessage(message)}
                />
              ) : (
                <AssistantMessage
                  key={message.id}
                  message={message}
                  modelLabel={buildAssistantModelLabel(config, message)}
                  onRetry={(itemId) => onRetry(session.id, message.id, itemId)}
                  onToggleFavorite={onToggleFavorite}
                  onUseAsReference={handleUseAsReference}
                  onPreview={(image) => setViewerImageId(image.id)}
                  notify={notify}
                  onMediaLoad={scrollToBottomIfNeeded}
                />
              ),
            )}
            <div ref={bottomRef} className="chat-bottom-anchor" />
          </div>
        )}
      </div>

      <div className="composer-dock">
        <div className="composer-dock-inner">
          <Composer
            config={config}
            settings={settings}
            value={value}
            attachments={attachments}
            inputRef={inputRef}
            isGenerating={isGenerating}
            onValueChange={setValue}
            onSettingsChange={onSettingsChange}
            onAddFiles={(files) => void addFiles(files)}
            onRemoveAttachment={removeAttachment}
            onSubmit={handleSubmit}
            onOpenProviders={onOpenProviders}
          />
        </div>
      </div>

      {viewerImage && (
        <ImageLightbox
          image={viewerImage}
          index={0}
          total={1}
          config={config}
          canGoPrev={false}
          canGoNext={false}
          onPrev={() => undefined}
          onNext={() => undefined}
          onClose={() => setViewerImageId(null)}
          onFavorite={onToggleFavorite}
          notify={notify}
        />
      )}
    </section>
  );
}
