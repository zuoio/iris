import { useEffect, useRef, useState } from "react";
import { Check, ImageOff, Loader2, X } from "lucide-react";
import type { GalleryMaterial, GalleryMaterialGroup, PoseImageKind } from "../../shared/types";

export function materialChoiceLabel(value: GalleryMaterial) {
  return value.poseImage === "depth" ? `${value.name} · 深度图` : value.name;
}

function OriginalImage({ material }: { material: GalleryMaterial }) {
  const [status, setStatus] = useState<"loading" | "loaded" | "error">("loading");
  return (
    <div className="material-preview-image" aria-busy={status === "loading"}>
      {status === "loading" && <span className="material-preview-status" role="status"><Loader2 size={18} className="spin" /> 正在加载原图…</span>}
      {status === "error" ? <span className="material-preview-status" role="alert"><ImageOff size={20} /> 原图暂不可用。<button type="button"
        className="button button-secondary" onClick={() => setStatus("loading")}>重试</button></span>
        : <img className={status === "loaded" ? "" : "is-loading"} src={material.originalUrl} alt={materialChoiceLabel(material)}
          referrerPolicy="no-referrer" onLoad={() => setStatus("loaded")} onError={() => setStatus("error")} />}
    </div>
  );
}

export function MaterialPreview({ group, initial, selectedId, onSelect, onClose }: {
  group: GalleryMaterialGroup; initial: GalleryMaterial; selectedId?: string;
  onSelect: (value: GalleryMaterial) => void; onClose: () => void;
}) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [value, setValue] = useState(initial);
  const mode = value.poseImage;
  const available = group.variants.filter((item) => item.poseImage === mode);
  const modes = (["model", "depth"] as const).filter((kind) => group.variants.some((item) => item.poseImage === kind));
  const changeMode = (kind: PoseImageKind) => {
    const variants = group.variants.filter((item) => item.poseImage === kind);
    const next = variants.find((item) => item.view === value.view) ?? variants[0];
    if (next) setValue(next);
  };
  useEffect(() => {
    const dialog = dialogRef.current;
    dialog?.showModal();
    return () => dialog?.close();
  }, []);
  return (
    <dialog ref={dialogRef} className="material-preview" aria-labelledby="material-preview-title"
      onCancel={(event) => { event.preventDefault(); onClose(); }} onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}>
      <div className="material-preview-body">
        <header className="material-preview-header">
          <div><h2 id="material-preview-title">{group.name}</h2><p>{value.view ? `${value.view} · ` : ""}{mode === "depth" ? "深度图" : mode === "model" ? "素体白模" : "原图预览"}</p></div>
          <button type="button" className="icon-button" onClick={onClose} aria-label="关闭素材大图"><X size={20} /></button>
        </header>
        <OriginalImage key={value.id} material={value} />
        <footer className="material-preview-footer">
          {value.description && <p title={value.description}>{value.description}</p>}
          <div className="material-preview-controls">
            {modes.length > 1 && <div className="material-mode-buttons" role="group" aria-label="预览姿势图类型">
              {modes.map((kind) => <button type="button" key={kind} className="button button-secondary"
                aria-pressed={mode === kind} onClick={() => changeMode(kind)}>{kind === "depth" ? "深度图" : "素体白模"}</button>)}
            </div>}
            {available.length > 1 && <label>视角<select aria-label="预览视角" value={value.id} onChange={(event) => {
              const next = available.find((item) => item.id === event.target.value);
              if (next) setValue(next);
            }}>{available.map((item) => <option key={item.id} value={item.id}>{item.view || item.name}</option>)}</select></label>}
            <button type="button" className="button button-primary" onClick={() => onSelect(value)}>
              {selectedId === value.id ? "移除此素材" : "选用这张图"}<Check size={16} />
            </button>
          </div>
        </footer>
      </div>
    </dialog>
  );
}
