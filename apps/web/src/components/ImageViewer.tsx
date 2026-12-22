import { useEffect, useLayoutEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { AlertCircle, Check, ChevronDown, ChevronLeft, ChevronRight, X, ZoomIn, ZoomOut } from "lucide-react";
import { formatDimensions } from "../lib/format";

interface ImageViewerProps {
  image: { id: string; url: string; alt: string; width?: number; height?: number };
  title: string;
  eyebrow: string;
  onClose: () => void;
  navigation?: { index: number; total: number; canGoPrev: boolean; canGoNext: boolean; onPrev: () => void; onNext: () => void };
  children: ReactNode;
  actions: ReactNode;
}

const MIN_ZOOM = 10;
const MAX_ZOOM = 500;
const ZOOM_STEP = 25;
const ZOOM_PRESETS = [10, 25, 50, 75, 100, 125, 150, 200, 250, 300, 400, 500];

function clampZoom(value: number): number {
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, Math.round(value)));
}

export function ImageViewer({ image, title, eyebrow, navigation, onClose, children, actions }: ImageViewerProps) {
  const { index = 0, total = 0, canGoPrev = false, canGoNext = false, onPrev, onNext } = navigation ?? {};
  const [naturalSize, setNaturalSize] = useState<{ id: string; url: string; width: number; height: number }>();
  const size = image.width && image.height ? { width: image.width, height: image.height }
    : naturalSize?.id === image.id && naturalSize.url === image.url ? naturalSize : undefined;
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
  const [zoomMode, setZoomMode] = useState<"fit" | "manual">("fit");
  const [manualZoom, setManualZoom] = useState(100);
  const [fitZoom, setFitZoom] = useState(100);
  const [imageFailed, setImageFailed] = useState(false);
  const [loadAttempt, setLoadAttempt] = useState(0);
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
    setLoadAttempt(0);
    setZoomMenuOpen(false);
    pendingZoomAnchorRef.current = null;
    dragRef.current = null;
    setDragging(false);
  }, [image.id, image.url]);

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
      const canvas = viewport.firstElementChild;
      if (!canvas || !size) return;
      // Use the shared layout's actual gutters at every breakpoint.
      const padding = getComputedStyle(canvas);
      const availableWidth = Math.max(1, rect.width - parseFloat(padding.paddingLeft) - parseFloat(padding.paddingRight));
      const availableHeight = Math.max(1, rect.height - parseFloat(padding.paddingTop) - parseFloat(padding.paddingBottom));
      const scale = Math.min(
        availableWidth / Math.max(1, size.width),
        availableHeight / Math.max(1, size.height),
        1,
      );
      setFitZoom(clampZoom(scale * 100));
    };

    updateFit();
    if (typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(updateFit);
    observer.observe(viewport);
    return () => observer.disconnect();
  }, [image.id, image.url, size?.width, size?.height]);

  useEffect(() => {
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const previousFocus = document.activeElement as HTMLElement | null;
    const focusTimer = window.setTimeout(() => closeRef.current?.focus(), 20);
    return () => {
      window.clearTimeout(focusTimer);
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
        onPrev?.();
      } else if (!zoomMenuOpen && event.key === "ArrowRight" && canGoNext) {
        onNext?.();
      }
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [onClose, onPrev, onNext, canGoPrev, canGoNext, zoomMenuOpen]);

  return createPortal(
    <div
      className="lightbox-layer"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div className="lightbox-dialog" role="dialog" aria-modal="true" aria-label={title}
        onKeyDown={(event) => {
          if (event.key !== "Tab") return;
          const items = Array.from(event.currentTarget.querySelectorAll<HTMLElement>(
            'button:not([disabled]), input:not([disabled]), a[href], [tabindex="0"]',
          )).filter((item) => item.getClientRects().length);
          const first = items[0], last = items.at(-1);
          if (event.shiftKey && document.activeElement === first && last) { event.preventDefault(); last.focus(); }
          if (!event.shiftKey && document.activeElement === last && first) { event.preventDefault(); first.focus(); }
        }}>
        <div className="lightbox-stage">
          <div className="lightbox-stage-top">
            {navigation && <span className="lightbox-counter">
              {String(index + 1).padStart(2, "0")} / {String(total).padStart(2, "0")}
            </span>}
            {size && <span className="lightbox-stage-meta">{formatDimensions(size.width, size.height)} px</span>}
          </div>

          {navigation && (<button
            type="button"
            className="lightbox-nav is-prev"
            onClick={onPrev}
            disabled={!canGoPrev}
            aria-label="上一张"
          >
            <ChevronLeft size={22} />
          </button>)}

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
                  <button type="button" className="lightbox-retry" onClick={() => { setImageFailed(false); setLoadAttempt((attempt) => attempt + 1); }}>重试</button>
                </div>
              ) : (
                <>
                  {!size && <span className="lightbox-image-error" role="status">正在加载原图…</span>}
                  <img
                    key={`${image.id}:${image.url}:${loadAttempt}`}
                    ref={imageRef}
                    className="lightbox-image"
                    src={image.url}
                    alt={image.alt}
                    referrerPolicy="no-referrer"
                    style={size ? { width: `${Math.max(1, Math.round((size.width * zoom) / 100))}px` } : { width: 1, visibility: "hidden" }}
                    onLoad={({ currentTarget }) => {
                      if (!image.width || !image.height) setNaturalSize({ id: image.id, url: image.url,
                        width: currentTarget.naturalWidth, height: currentTarget.naturalHeight });
                    }}
                    draggable={false}
                    onDragStart={(event) => event.preventDefault()}
                    onError={() => setImageFailed(true)}
                  />
                </>
              )}
            </div>
          </div>

          {navigation && (<button
            type="button"
            className="lightbox-nav is-next"
            onClick={onNext}
            disabled={!canGoNext}
            aria-label="下一张"
          >
            <ChevronRight size={22} />
          </button>)}

          {size && !imageFailed && <div className="lightbox-zoom-bar" role="group" aria-label="图片缩放">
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
          </div>}
        </div>

        <aside className="lightbox-panel">
          <header className="lightbox-head">
            <div><span className="eyebrow">{eyebrow}</span><h2>{title}</h2></div>
            <button ref={closeRef} type="button" className="lightbox-close" onClick={onClose} aria-label={`关闭${title}`}>
              <X size={19} />
            </button>
          </header>
          <div className="lightbox-scroll">{children}</div>
          <footer className="lightbox-foot">{actions}</footer>
        </aside>
      </div>
    </div>,
    document.body,
  );
}
