import { useEffect, useRef, useState } from "react";
import { Check, Loader2, RotateCcw, X, ZoomIn, ZoomOut } from "lucide-react";
import {
  clamp,
  clampCropCenter,
  getCropRect,
  getCropOutputSize,
  renderCrop,
  type CropPoint,
} from "../lib/imageCrop";

export interface CropImageSource {
  id: string;
  url: string;
  width: number;
  height: number;
  label: string;
}

export interface CroppedImageResult {
  url: string;
  width: number;
  height: number;
}

interface ImageCropDialogProps {
  image: CropImageSource;
  /** Ratio of the image this crop has to match, expressed as width / height. */
  targetRatio: number;
  onCancel: () => void;
  onConfirm: (result: CroppedImageResult) => void | Promise<void>;
}

const MIN_ZOOM = 1;
const MAX_ZOOM = 4;

export function ImageCropDialog({ image, targetRatio, onCancel, onConfirm }: ImageCropDialogProps) {
  const stageRef = useRef<HTMLDivElement>(null);
  const imageRef = useRef<HTMLImageElement>(null);
  const dragRef = useRef<{
    pointerId: number;
    lastX: number;
    lastY: number;
    /** Source pixels covered by one rendered pixel, captured when the drag starts. */
    scaleX: number;
    scaleY: number;
  } | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [failed, setFailed] = useState(false);
  const [zoom, setZoom] = useState(MIN_ZOOM);
  const [center, setCenter] = useState<CropPoint>({ x: 0.5, y: 0.5 });
  const [dragging, setDragging] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const ratio = Number.isFinite(targetRatio) && targetRatio > 0 ? targetRatio : 1;
  const crop = getCropRect(image.width, image.height, ratio, zoom, center);
  const output = getCropOutputSize(crop, ratio);

  useEffect(() => {
    setLoaded(false);
    setFailed(false);
    setZoom(MIN_ZOOM);
    setCenter({ x: 0.5, y: 0.5 });
    setError(null);
  }, [image.id]);

  // A blob that the file picker already probed is cached by the browser, so the
  // <img> can be `complete` the moment React inserts it. Such an element never
  // dispatches `load`, which would otherwise leave the stage spinning forever.
  useEffect(() => {
    const source = imageRef.current;
    if (!source || !source.complete) return;
    if (source.naturalWidth > 0) setLoaded(true);
    else setFailed(true);
  }, [image.id, image.url]);

  const applyCenter = (next: CropPoint) => {
    setCenter(clampCropCenter(image.width, image.height, crop, next));
  };

  const handlePointerDown = (event: React.PointerEvent<HTMLDivElement>) => {
    if (!loaded || busy) return;
    if (event.pointerType === "mouse" && event.button !== 0) return;
    const stage = stageRef.current;
    if (!stage) return;
    event.preventDefault();
    // A fast drag can end outside the stage; capturing keeps the gesture alive.
    try {
      stage.setPointerCapture(event.pointerId);
    } catch {
      // Capture is an optimisation only; pointerup still ends the drag.
    }
    const rect = stage.getBoundingClientRect();
    dragRef.current = {
      pointerId: event.pointerId,
      lastX: event.clientX,
      lastY: event.clientY,
      scaleX: crop.width / Math.max(1, rect.width),
      scaleY: crop.height / Math.max(1, rect.height),
    };
    setDragging(true);
  };

  const handlePointerMove = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    // Tracking the previous sample keeps the zoom/pan state out of the gesture:
    // the frame follows the pointer exactly even while React re-renders.
    const deltaX = event.clientX - drag.lastX;
    const deltaY = event.clientY - drag.lastY;
    if (deltaX === 0 && deltaY === 0) return;
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    const clampToStage = (value: number, half: number) =>
      half >= 0.5 ? 0.5 : Math.min(1 - half + 1e-9, Math.max(half - 1e-9, value));
    setCenter((current) => {
      return {
        x: clampToStage(current.x + (deltaX * drag.scaleX) / image.width, crop.width / 2 / image.width),
        y: clampToStage(current.y + (deltaY * drag.scaleY) / image.height, crop.height / 2 / image.height),
      };
    });
  };

  const stopDragging = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current;
    if (!drag || drag.pointerId !== event.pointerId) return;
    dragRef.current = null;
    setDragging(false);
    const stage = stageRef.current;
    if (stage?.hasPointerCapture(event.pointerId)) {
      try {
        stage.releasePointerCapture(event.pointerId);
      } catch {
        // The browser may have released the capture after a cancel.
      }
    }
  };

  const handleZoomChange = (nextZoom: number) => {
    const safeZoom = clamp(nextZoom, MIN_ZOOM, MAX_ZOOM);
    setZoom(safeZoom);
    // Keep the crop centered on the same spot while the window grows or shrinks.
    setCenter((current) =>
      clampCropCenter(
        image.width,
        image.height,
        getCropRect(image.width, image.height, ratio, safeZoom, current),
        current,
      ),
    );
  };

  const reset = () => {
    setZoom(MIN_ZOOM);
    setCenter({ x: 0.5, y: 0.5 });
    setError(null);
  };

  /** Re-centers the crop on a point picked by clicking the stage. */
  const handleStageClick = (event: React.MouseEvent<HTMLDivElement>) => {
    if (!loaded || busy) return;
    const stage = stageRef.current;
    if (!stage) return;
    const rect = stage.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const stageX = clamp(event.clientX - rect.left, 0, rect.width);
    const stageY = clamp(event.clientY - rect.top, 0, rect.height);
    applyCenter({
      x: (crop.x + (stageX / rect.width) * crop.width) / image.width,
      y: (crop.y + (stageY / rect.height) * crop.height) / image.height,
    });
  };

  const handleConfirm = async () => {
    if (!loaded || busy) return;
    const source = imageRef.current;
    if (!source || source.naturalWidth === 0 || source.naturalHeight === 0) {
      setError("图片尚未加载完成，请稍后再试。");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const { blob, width, height } = await renderCrop(source, crop, ratio);
      const resultUrl = URL.createObjectURL(blob);
      try {
        await onConfirm({ url: resultUrl, width, height });
      } catch (reason) {
        URL.revokeObjectURL(resultUrl);
        throw reason;
      }
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "图片裁剪失败，请重试。");
    } finally {
      setBusy(false);
    }
  };

  // Place the frame so the visible window sits exactly on the current crop:
  // left% = -(crop.x / crop.width) of the frame's own (zoomed) size.
  const view = {
    width: image.width / crop.width,
    height: image.height / crop.height,
    left: -(crop.x / crop.width),
    top: -(crop.y / crop.height),
  };
  const percent = (value: number) => `${(value * 100).toFixed(4)}%`;

  return (
    <div className="compare-crop-view">
      <div className="compare-dialog-head">
        <div>
          <span className="compare-eyebrow">调整比例</span>
          <h2>裁剪图片后进行对比</h2>
          <p>需要裁剪为 {formatRatio(ratio)} 才能与基准图对比，拖动图片调整取景范围。</p>
        </div>
        <button type="button" className="modal-close" onClick={onCancel} disabled={busy} aria-label="取消裁剪">
          <X size={18} />
        </button>
      </div>

      {failed ? (
        <div className="compare-empty-state">
          <strong>图片加载失败</strong>
          <span>无法读取这张图片，请换一张再试。</span>
        </div>
      ) : (
        <>
          <div
            ref={stageRef}
            className={`compare-crop-stage ${loaded ? "is-ready" : "is-loading"} ${dragging ? "is-dragging" : ""}`}
            style={{ aspectRatio: `${ratio}` }}
            onPointerDown={handlePointerDown}
            onPointerMove={handlePointerMove}
            onPointerUp={stopDragging}
            onPointerCancel={stopDragging}
            onClick={handleStageClick}
          >
            {!loaded && <Loader2 size={22} className="spin compare-loading-icon" />}
            <div
              className="compare-crop-frame"
              style={{
                width: percent(view.width),
                height: percent(view.height),
                left: percent(view.left),
                top: percent(view.top),
              }}
            >
              <img
                ref={imageRef}
                src={image.url}
                alt={image.label}
                draggable={false}
                onLoad={() => setLoaded(true)}
                onError={() => setFailed(true)}
              />
            </div>
            {loaded && !busy && <span className="compare-crop-hint">拖动调整取景</span>}
          </div>
          <div className="compare-crop-controls">
            <label htmlFor="compare-crop-zoom">缩放</label>
            <button
              type="button"
              className="compare-icon-button"
              onClick={() => handleZoomChange(zoom - 0.25)}
              disabled={!loaded || busy || zoom <= MIN_ZOOM}
              aria-label="缩小取景范围"
            >
              <ZoomOut size={14} />
            </button>
            <input
              id="compare-crop-zoom"
              type="range"
              min={MIN_ZOOM}
              max={MAX_ZOOM}
              step="0.01"
              value={zoom}
              onChange={(event) => handleZoomChange(Number(event.target.value))}
              disabled={!loaded || busy}
              aria-valuetext={`${Math.round(zoom * 100)}%`}
            />
            <button
              type="button"
              className="compare-icon-button"
              onClick={() => handleZoomChange(zoom + 0.25)}
              disabled={!loaded || busy || zoom >= MAX_ZOOM}
              aria-label="放大取景范围"
            >
              <ZoomIn size={14} />
            </button>
            <span className="compare-crop-zoom-value">{Math.round(zoom * 100)}%</span>
            <button
              type="button"
              className="button button-quiet"
              onClick={reset}
              disabled={!loaded || busy || (zoom === MIN_ZOOM && center.x === 0.5 && center.y === 0.5)}
            >
              <RotateCcw size={14} />
              重置
            </button>
          </div>
          <p className="compare-crop-meta">
            输出 {output.width} × {output.height} px · 点击画面另一处可直接把取景框移过去
          </p>
        </>
      )}

      {error && <p className="compare-form-error compare-crop-error">{error}</p>}

      <div className="compare-dialog-foot">
        <button type="button" className="button button-secondary" onClick={onCancel} disabled={busy}>
          返回选择
        </button>
        <button
          type="button"
          className="button button-primary"
          onClick={() => void handleConfirm()}
          disabled={!loaded || failed || busy}
        >
          {busy ? <Loader2 size={15} className="spin" /> : <Check size={15} />}
          {busy ? "处理中…" : "完成裁剪"}
        </button>
      </div>
    </div>
  );
}

/** Human readable ratio such as "16:9" or "1086:1448" for unusual ratios. */
export function formatRatio(ratio: number): string {
  if (!Number.isFinite(ratio) || ratio <= 0) return "1:1";
  const presets: Array<[number, string]> = [
    [1, "1:1"],
    [4 / 3, "4:3"],
    [3 / 2, "3:2"],
    [16 / 9, "16:9"],
    [9 / 16, "9:16"],
    [2 / 3, "2:3"],
    [3 / 4, "3:4"],
  ];
  for (const [value, label] of presets) {
    if (Math.abs(ratio - value) < 0.002) return label;
  }
  const [width, height] = simplifyRatio(ratio);
  return `${width}:${height}`;
}

function simplifyRatio(ratio: number): [number, number] {
  if (Math.abs(ratio - Math.round(ratio)) < 0.002) return [Math.round(ratio), 1];
  // Express the ratio against 1000 and reduce, which is precise enough for display.
  const numerator = Math.round(ratio * 1000);
  const denominator = 1000;
  const gcd = (a: number, b: number): number => (b === 0 ? a : gcd(b, a % b));
  const divisor = gcd(numerator, denominator) || 1;
  return [numerator / divisor, denominator / divisor];
}
