import { useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AlertTriangle, Loader2, X } from "lucide-react";
import { errorMessage } from "../lib/format";

interface ConfirmDialogProps {
  open: boolean;
  title: string;
  description: string;
  confirmLabel?: string;
  cancelLabel?: string;
  tone?: "danger" | "default";
  onConfirm: () => void | Promise<void>;
  onClose: () => void;
}

export function ConfirmDialog({
  open,
  title,
  description,
  confirmLabel = "确认删除",
  cancelLabel = "取消",
  tone = "danger",
  onConfirm,
  onClose,
}: ConfirmDialogProps) {
  const titleId = useId();
  const descriptionId = useId();
  const cancelRef = useRef<HTMLButtonElement>(null);
  const busyRef = useRef(false);
  const onCloseRef = useRef(onClose);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    onCloseRef.current = onClose;
  }, [onClose]);

  useEffect(() => {
    if (!open) {
      busyRef.current = false;
      setBusy(false);
      setError(null);
      return;
    }

    // Reset state each time the dialog opens, but never during an in-flight action.
    busyRef.current = false;
    setBusy(false);
    setError(null);

    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const focusTimer = window.setTimeout(() => cancelRef.current?.focus(), 20);

    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !busyRef.current) onCloseRef.current();
    };
    window.addEventListener("keydown", handleKeyDown);

    return () => {
      window.clearTimeout(focusTimer);
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [open]);

  if (!open) return null;

  const handleConfirm = async () => {
    // A synchronous lock is required: state updates do not disable the button
    // until React re-renders, leaving a window for duplicate clicks.
    if (busyRef.current) return;
    busyRef.current = true;
    setBusy(true);
    setError(null);
    try {
      await onConfirm();
      onClose();
    } catch (reason) {
      setError(errorMessage(reason));
      busyRef.current = false;
      setBusy(false);
    }
  };

  return createPortal(
    <div
      className="modal-layer"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget && !busyRef.current) onClose();
      }}
    >
      <div
        className="modal-card confirm-card"
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        aria-describedby={descriptionId}
        aria-busy={busy}
      >
        <div className={`confirm-mark ${tone === "danger" ? "is-danger" : ""}`}>
          <AlertTriangle size={20} strokeWidth={1.8} />
        </div>
        <div className="confirm-copy">
          <h2 id={titleId}>{title}</h2>
          <p id={descriptionId}>{description}</p>
          {error && <p className="confirm-error">{error}</p>}
        </div>
        <div className="confirm-actions">
          <button
            ref={cancelRef}
            type="button"
            className="button button-secondary"
            onClick={onClose}
            disabled={busy}
          >
            {cancelLabel}
          </button>
          <button
            type="button"
            className={`button ${tone === "danger" ? "button-danger" : "button-primary"}`}
            onClick={() => void handleConfirm()}
            disabled={busy}
          >
            {busy && <Loader2 size={15} className="spin" />}
            {busy ? "处理中…" : confirmLabel}
          </button>
        </div>
        <button
          type="button"
          className="modal-close"
          aria-label="关闭"
          onClick={onClose}
          disabled={busy}
        >
          <X size={18} />
        </button>
      </div>
    </div>,
    document.body,
  );
}
