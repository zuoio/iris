import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  AlertCircle,
  ArrowDownUp,
  Check,
  CheckSquare,
  ImageIcon,
  Loader2,
  Search,
  Star,
  Trash2,
  X,
} from "lucide-react";
import type { AppConfig, ImageRecord, ImageReference } from "../../shared/types";
import { fetchImages, deleteImages } from "../api";
import {
  errorMessage,
  formatDimensions,
  getModelLabel,
  isAbortError,
} from "../lib/format";
import type { ToastTone } from "../types";
import { ConfirmDialog } from "./ConfirmDialog";
import { ImageLightbox } from "./ImageLightbox";

interface LibraryViewProps {
  config: AppConfig;
  refreshToken: number;
  onReference: (reference: ImageReference) => void;
  referenceFull: boolean;
  onOpenCreate: () => void;
  onFavoriteImage: (image: ImageRecord, favorite: boolean) => Promise<void>;
  onDeleted: (ids: string[]) => void;
  notify: (message: string, tone?: ToastTone) => void;
}

type Filter = "all" | "favorite";
type Sort = "newest" | "oldest";

const PAGE_SIZE = 36;

function getColumnCount(): number {
  if (typeof window === "undefined") return 4;
  if (window.innerWidth >= 1280) return 4;
  if (window.innerWidth >= 760) return 3;
  return 2;
}

function useColumnCount(): number {
  const [count, setCount] = useState(getColumnCount);
  useEffect(() => {
    const handleResize = () => setCount(getColumnCount());
    window.addEventListener("resize", handleResize);
    return () => window.removeEventListener("resize", handleResize);
  }, []);
  return count;
}

function distributeItems(items: ImageRecord[], columnsCount: number): ImageRecord[][] {
  const columns: ImageRecord[][] = Array.from({ length: columnsCount }, () => []);
  const heights = new Array<number>(columnsCount).fill(0);
  for (const image of items) {
    let shortest = 0;
    for (let index = 1; index < heights.length; index += 1) {
      if (heights[index] < heights[shortest]) shortest = index;
    }
    columns[shortest].push(image);
    const ratio = image.width / image.height;
    heights[shortest] += (ratio > 0 ? 1 / ratio : 1) + 0.045;
  }
  return columns;
}

const SKELETON_RATIOS = [
  [0.78, 1.22],
  [1.32, 0.86],
  [1, 1.3],
  [0.68, 1.05],
  [1.18, 0.9],
  [0.9, 1.25],
];

function CardSkeletons({ columns }: { columns: number }) {
  return (
    <div className="art-grid art-grid-skeleton" aria-hidden="true">
      {Array.from({ length: columns }, (_, columnIndex) => (
        <div className="art-column" key={columnIndex}>
          {(SKELETON_RATIOS[columnIndex % SKELETON_RATIOS.length] ?? [1, 1]).map(
            (ratio, itemIndex) => (
              <div
                key={`${ratio}-${itemIndex}`}
                className="art-skeleton"
                style={{ aspectRatio: `1 / ${ratio}` }}
              >
                <span />
              </div>
            ),
          )}
        </div>
      ))}
    </div>
  );
}

export function LibraryView({
  config,
  refreshToken,
  onOpenCreate, onReference, referenceFull,
  onFavoriteImage,
  onDeleted,
  notify,
}: LibraryViewProps) {
  const [items, setItems] = useState<ImageRecord[]>([]);
  const [total, setTotal] = useState(0);
  const [hasMore, setHasMore] = useState(false);
  const [query, setQuery] = useState("");
  const [debouncedQuery, setDebouncedQuery] = useState("");
  const [filter, setFilter] = useState<Filter>("all");
  const [sort, setSort] = useState<Sort>("newest");
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [reloadToken, setReloadToken] = useState(0);
  const [selectionMode, setSelectionMode] = useState(false);
  const [selectedIds, setSelectedIds] = useState<Set<string>>(new Set());
  const [viewerId, setViewerId] = useState<string | null>(null);
  const [deleteTarget, setDeleteTarget] = useState<string[] | null>(null);
  const [favoriteBusyId, setFavoriteBusyId] = useState<string | null>(null);
  const listVersionRef = useRef(0);
  const columnCount = useColumnCount();
  const artColumns = useMemo(() => distributeItems(items, columnCount), [items, columnCount]);

  useEffect(() => {
    const timer = window.setTimeout(() => setDebouncedQuery(query.trim()), 280);
    return () => window.clearTimeout(timer);
  }, [query]);

  useEffect(() => {
    const version = ++listVersionRef.current;
    const controller = new AbortController();
    setLoading(true);
    setError(null);
    setSelectedIds(new Set());
    setItems([]);

    fetchImages({
      offset: 0,
      limit: PAGE_SIZE,
      query: debouncedQuery,
      favorite: filter === "favorite" ? true : undefined,
      sort,
      signal: controller.signal,
    })
      .then((data) => {
        if (version !== listVersionRef.current) return;
        setItems(data.items);
        setTotal(data.total);
        setHasMore(data.hasMore);
      })
      .catch((reason) => {
        if (isAbortError(reason) || version !== listVersionRef.current) return;
        setError(errorMessage(reason));
      })
      .finally(() => {
        if (version === listVersionRef.current) setLoading(false);
      });

    return () => controller.abort();
  }, [debouncedQuery, filter, sort, refreshToken, reloadToken]);

  useEffect(() => {
    if (!viewerId) return;
    if (!items.some((image) => image.id === viewerId) && !loading) {
      setViewerId(null);
    }
  }, [items, viewerId, loading]);

  const loadMore = async () => {
    if (loadingMore || loading || !hasMore) return;
    const version = listVersionRef.current;
    setLoadingMore(true);
    try {
      const data = await fetchImages({
        offset: items.length,
        limit: PAGE_SIZE,
        query: debouncedQuery,
        favorite: filter === "favorite" ? true : undefined,
        sort,
      });
      if (version !== listVersionRef.current) return;
      setItems((current) => {
        const seen = new Set(current.map((image) => image.id));
        return [...current, ...data.items.filter((image) => !seen.has(image.id))];
      });
      setTotal(data.total);
      setHasMore(data.hasMore);
    } catch (reason) {
      notify(errorMessage(reason), "error");
    } finally {
      if (version === listVersionRef.current) setLoadingMore(false);
    }
  };

  const toggleSelectionMode = () => {
    setSelectionMode((current) => !current);
    setSelectedIds(new Set());
  };

  const toggleSelected = (id: string) => {
    setSelectedIds((current) => {
      const next = new Set(current);
      if (next.has(id)) {
        next.delete(id);
      } else {
        if (next.size >= 100) {
          notify("一次最多选择 100 张作品。", "error");
          return current;
        }
        next.add(id);
      }
      return next;
    });
  };

  const changeFavorite = useCallback(
    async (image: ImageRecord, favorite: boolean) => {
      await onFavoriteImage(image, favorite);
      if (filter === "favorite" && !favorite) {
        setItems((current) => current.filter((item) => item.id !== image.id));
        setTotal((current) => Math.max(0, current - 1));
        setViewerId(null);
      } else {
        setItems((current) =>
          current.map((item) => (item.id === image.id ? { ...item, favorite } : item)),
        );
      }
    },
    [filter, onFavoriteImage],
  );

  const handleCardFavorite = async (image: ImageRecord) => {
    if (favoriteBusyId) return;
    setFavoriteBusyId(image.id);
    const next = !image.favorite;
    try {
      await changeFavorite(image, next);
      notify(next ? "已加入收藏" : "已取消收藏", "success");
    } catch (reason) {
      notify(errorMessage(reason), "error");
    } finally {
      setFavoriteBusyId(null);
    }
  };

  const requestDelete = (ids: string[]) => {
    if (ids.length === 0) return;
    setDeleteTarget(ids);
  };

  const confirmDelete = async () => {
    if (!deleteTarget) return;
    const ids = deleteTarget;
    await deleteImages(ids);
    const removed = new Set(ids);
    setItems((current) => current.filter((image) => !removed.has(image.id)));
    setTotal((current) => Math.max(0, current - ids.length));
    setSelectedIds((current) => {
      const next = new Set(current);
      for (const id of ids) next.delete(id);
      return next;
    });
    if (viewerId && removed.has(viewerId)) setViewerId(null);
    onDeleted(ids);
    setReloadToken((current) => current + 1);
    notify(ids.length > 1 ? `已删除 ${ids.length} 张作品` : "作品已删除", "success");
  };

  const viewerIndex = viewerId
    ? items.findIndex((image) => image.id === viewerId)
    : -1;
  const viewerImage = viewerIndex >= 0 ? items[viewerIndex] : null;
  const allLoadedSelected = items.length > 0 && items.every((image) => selectedIds.has(image.id));
  const activeDeletePrompt =
    deleteTarget && deleteTarget.length === 1
      ? items.find((image) => image.id === deleteTarget[0])?.prompt
      : undefined;

  const renderArtCard = (image: ImageRecord) => {
    const selected = selectedIds.has(image.id);
    const favoriteBusy = favoriteBusyId === image.id;
    return (
      <div
        key={image.id}
        className={`art-card ${selected ? "is-selected" : ""} ${selectionMode ? "is-selectable" : ""}`}
      >
        <button
          type="button"
          className="art-hit"
          onClick={() => {
            if (selectionMode) toggleSelected(image.id);
            else setViewerId(image.id);
          }}
          aria-label={
            selectionMode
              ? `${selected ? "取消选择" : "选择"}作品：${image.prompt.slice(0, 28)}`
              : `查看作品详情：${image.prompt.slice(0, 28)}`
          }
        >
          <span className="art-media" style={{ aspectRatio: `${image.width} / ${image.height}` }}>
            <img
              src={image.thumbnailUrl}
              alt={`生成结果：${image.prompt}`}
              loading="lazy"
              onError={(event) => {
                const target = event.currentTarget;
                if (target.dataset.originalTried) return;
                target.dataset.originalTried = "true";
                target.src = image.url;
              }}
            />
            <span className="art-overlay">
              <span className="art-overlay-prompt">{image.prompt}</span>
              <span className="art-overlay-meta">
                {formatDimensions(image.width, image.height)} ·{" "}
                {getModelLabel(config, image.providerId, image.model)}
              </span>
            </span>
          </span>
        </button>

        {!selectionMode && (
          <button
            type="button"
            className={`art-favorite ${image.favorite ? "is-active" : ""}`}
            onClick={() => void handleCardFavorite(image)}
            disabled={favoriteBusy}
            aria-label={image.favorite ? "取消收藏" : "收藏作品"}
            aria-pressed={image.favorite}
          >
            {favoriteBusy ? (
              <Loader2 size={14} className="spin" />
            ) : (
              <Star size={14} fill={image.favorite ? "currentColor" : "none"} />
            )}
          </button>
        )}

        {selectionMode && (
          <span className="art-check" aria-hidden="true">
            {selected && <Check size={13} strokeWidth={2.6} />}
          </span>
        )}
      </div>
    );
  };

  return (
    <section className={`library-view ${selectionMode ? "has-selection-mode" : ""}`} aria-label="作品库">
      <div className="library-inner">
        <header className="library-header">
          <div className="library-title-block">
            <span className="eyebrow">YOUR ARCHIVE</span>
            <h1>作品库</h1>
            <p>
              {loading
                ? "正在整理作品…"
                : `${debouncedQuery ? "找到 " : ""}${total} 张${filter === "favorite" ? "收藏" : "作品"} · 保存在本机`}
            </p>
          </div>
          <button
            type="button"
            className={`selection-entry ${selectionMode ? "is-active" : ""}`}
            onClick={toggleSelectionMode}
            disabled={loading || total === 0}
          >
            {selectionMode ? <Check size={15} /> : <CheckSquare size={15} />}
            {selectionMode ? "完成" : "选择"}
          </button>
        </header>

        <div className="library-toolbar">
          <div className="filter-tabs" role="group" aria-label="作品筛选">
            <button
              type="button"
              className={filter === "all" ? "is-active" : ""}
              onClick={() => setFilter("all")}
              aria-pressed={filter === "all"}
            >
              全部作品
            </button>
            <button
              type="button"
              className={filter === "favorite" ? "is-active" : ""}
              onClick={() => setFilter("favorite")}
              aria-pressed={filter === "favorite"}
            >
              <Star size={13} fill={filter === "favorite" ? "currentColor" : "none"} />
              收藏
            </button>
          </div>

          <div className="library-tools">
            <label className="search-field">
              <Search size={15} aria-hidden="true" />
              <input
                type="search"
                placeholder="搜索提示词"
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                aria-label="搜索作品提示词"
              />
              {query && (
                <button
                  type="button"
                  className="search-clear"
                  onClick={() => setQuery("")}
                  aria-label="清空搜索"
                >
                  <X size={13} />
                </button>
              )}
            </label>
            <button
              type="button"
              className="sort-button"
              onClick={() => setSort((current) => (current === "newest" ? "oldest" : "newest"))}
              title="切换排序方式"
            >
              <ArrowDownUp size={14} />
              {sort === "newest" ? "最新优先" : "最早优先"}
            </button>
          </div>
        </div>

        {error ? (
          <div className="library-error">
            <span className="library-error-icon">
              <AlertCircle size={20} />
            </span>
            <div>
              <strong>作品库读取失败</strong>
              <p>{error}</p>
            </div>
            <button
              type="button"
              className="button button-secondary"
              onClick={() => setReloadToken((value) => value + 1)}
            >
              重试
            </button>
          </div>
        ) : loading ? (
          <CardSkeletons columns={columnCount} />
        ) : items.length === 0 ? (
          <div className="library-empty">
            <div className="library-empty-mark">
              <ImageIcon size={24} strokeWidth={1.6} />
            </div>
            <h2>{debouncedQuery || filter === "favorite" ? "没有找到匹配的作品" : "作品库还是空的"}</h2>
            <p>
              {debouncedQuery || filter === "favorite"
                ? "换个关键词或筛选条件试试看。"
                : "开始一次创作，生成的作品会自动保存在这里。"}
            </p>
            {debouncedQuery || filter === "favorite" ? (
              <button
                type="button"
                className="button button-secondary"
                onClick={() => {
                  setQuery("");
                  setFilter("all");
                }}
              >
                清除筛选
              </button>
            ) : (
              <button type="button" className="button button-primary" onClick={onOpenCreate}>
                开始第一张创作
              </button>
            )}
          </div>
        ) : (
          <>
            <div className="art-grid">
              {artColumns.map((column, columnIndex) => (
                <div className="art-column" key={columnIndex}>
                  {column.map(renderArtCard)}
                </div>
              ))}
            </div>

            {hasMore && (
              <div className="load-more-wrap">
                <button
                  type="button"
                  className="button button-secondary load-more-button"
                  onClick={() => void loadMore()}
                  disabled={loadingMore}
                >
                  {loadingMore && <Loader2 size={14} className="spin" />}
                  {loadingMore ? "正在载入" : "加载更多"}
                </button>
              </div>
            )}
          </>
        )}
      </div>

      {selectionMode && (
        <div className="selection-dock" role="region" aria-label="批量操作">
          <div className="selection-count">
            <strong>{selectedIds.size}</strong>
            <span>已选择</span>
          </div>
          <div className="selection-actions">
            <button
              type="button"
              className="selection-text-button"
              onClick={() =>
                setSelectedIds(
                  allLoadedSelected ? new Set() : new Set(items.slice(0, 100).map((image) => image.id)),
                )
              }
            >
              {allLoadedSelected ? "取消全选" : "全选当前"}
            </button>
            <button
              type="button"
              className="selection-delete"
              disabled={selectedIds.size === 0}
              onClick={() => requestDelete([...selectedIds])}
            >
              <Trash2 size={14} />
              删除
            </button>
            <button
              type="button"
              className="selection-close"
              onClick={toggleSelectionMode}
              aria-label="退出选择模式"
            >
              <X size={15} />
            </button>
          </div>
        </div>
      )}

      {viewerImage && (
        <ImageLightbox
          image={viewerImage}
          index={viewerIndex}
          total={items.length}
          config={config}
          canGoPrev={viewerIndex > 0}
          canGoNext={viewerIndex < items.length - 1}
          onPrev={() => setViewerId(items[viewerIndex - 1]?.id ?? viewerId)}
          onNext={() => setViewerId(items[viewerIndex + 1]?.id ?? viewerId)}
          onClose={() => setViewerId(null)}
          onFavorite={changeFavorite}
          onReference={onReference} referenceFull={referenceFull}
          onDelete={(image) => requestDelete([image.id])}
          notify={notify}
        />
      )}

      <ConfirmDialog
        open={Boolean(deleteTarget)}
        title={
          deleteTarget && deleteTarget.length > 1
            ? `删除这 ${deleteTarget.length} 张作品？`
            : "删除这张作品？"
        }
        description={
          deleteTarget && deleteTarget.length > 1
            ? "作品文件将从本机永久移除，此操作无法撤销。"
            : activeDeletePrompt
              ? `“${activeDeletePrompt.slice(0, 64)}${activeDeletePrompt.length > 64 ? "…" : ""}” 将从本机永久移除，此操作无法撤销。`
              : "作品文件将从本机永久移除，此操作无法撤销。"
        }
        confirmLabel="删除作品"
        onConfirm={confirmDelete}
        onClose={() => setDeleteTarget(null)}
      />
    </section>
  );
}
