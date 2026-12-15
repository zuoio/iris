import { useLayoutEffect, useRef, useState, type FormEvent } from "react";
import { ImagePlus, Loader2, X } from "lucide-react";
import { MATERIAL_DESCRIPTION_LIMIT, MATERIAL_LABELS } from "../../shared/gallery";
import type { GalleryMaterial, MaterialCategory } from "../../shared/types";
import { uploadGalleryMaterial } from "../api";
import { errorMessage } from "../lib/format";

export function MaterialUploadDialog({ category, onSaved, onClose }: {
  category: MaterialCategory;
  onSaved: (material: GalleryMaterial) => void;
  onClose: () => void;
}) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const formRef = useRef<HTMLFormElement>(null);
  const fileRef = useRef<HTMLInputElement>(null);
  const resumeRef = useRef<HTMLButtonElement>(null);
  const mounted = useRef(false);
  const uploadLock = useRef(false);
  const pointerOnBackdrop = useRef(false);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState("");
  const [discard, setDiscard] = useState(false);

  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    mounted.current = true;
    dialog.showModal();
    fileRef.current?.focus();
    return () => { mounted.current = false; dialog.close(); };
  }, []);

  useLayoutEffect(() => {
    if (discard) resumeRef.current?.focus();
  }, [discard]);

  const keepEditing = () => {
    setDiscard(false);
    requestAnimationFrame(() => fileRef.current?.focus());
  };

  const requestClose = () => {
    if (uploadLock.current) return;
    if (discard) { keepEditing(); return; }
    const form = new FormData(formRef.current ?? undefined);
    const file = form.get("image");
    if ((file instanceof File && file.name) || String(form.get("name") ?? "").trim() || String(form.get("description") ?? "").trim()) {
      setDiscard(true);
    } else onClose();
  };

  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (uploadLock.current || discard) return;
    const form = new FormData(event.currentTarget);
    const file = form.get("image");
    if (!(file instanceof File) || !file.size) { setError("请选择一张要保存的图片。"); return; }
    if (file.size > 20 * 1024 * 1024) { setError("单张图片不能超过 20 MiB，请选择其他图片。"); return; }
    uploadLock.current = true;
    setUploading(true);
    setError("");
    try {
      const name = String(form.get("name") ?? "").trim() || file.name.replace(/\.[^.]+$/, "").slice(0, 60);
      const material = await uploadGalleryMaterial(file, category, name, String(form.get("description") ?? ""));
      if (mounted.current) onSaved(material);
    } catch (reason) { if (mounted.current) setError(errorMessage(reason)); }
    finally { uploadLock.current = false; if (mounted.current) setUploading(false); }
  };

  return (
    <dialog ref={dialogRef} className="modal-card material-upload-dialog" aria-labelledby="material-upload-title"
      aria-describedby="material-upload-description" aria-busy={uploading}
      onCancel={(event) => { event.preventDefault(); requestClose(); }}
      onPointerDown={(event) => { pointerOnBackdrop.current = event.target === event.currentTarget; }}
      onClick={(event) => { if (pointerOnBackdrop.current && event.target === event.currentTarget) requestClose(); pointerOnBackdrop.current = false; }}>
      <div className="material-upload-content">
        <header>
          <span className="material-upload-mark"><ImagePlus size={19} /></span>
          <h2 id="material-upload-title">{discard ? "放弃上传？" : "上传素材"}</h2>
          <p id="material-upload-description">{discard ? "已填写的信息和选中的图片不会保存。" : `添加到「${MATERIAL_LABELS[category]}」。原图保存在本机，单张不超过 20 MiB。`}</p>
          <button type="button" className="modal-close" aria-label="关闭上传素材" disabled={uploading} onClick={requestClose}><X size={18} /></button>
        </header>
        <form ref={formRef} className="material-upload" hidden={discard} onSubmit={(event) => void submit(event)}>
          <label>图片<input ref={fileRef} name="image" type="file" required disabled={uploading} onChange={() => setError("")} accept="image/png,image/jpeg,image/webp,image/gif" /></label>
          <label>名称（可选）<input name="name" disabled={uploading} maxLength={60} placeholder="留空则使用文件名" /></label>
          <label>提示词描述（可选）<textarea name="description" disabled={uploading} maxLength={MATERIAL_DESCRIPTION_LIMIT}
            rows={3} placeholder="描述希望保留的特征，可在模板里引用" /></label>
          {error && <p className="material-error" role="alert">{error}</p>}
          <div className="material-form-actions">
            <button type="button" className="button button-secondary" disabled={uploading} onClick={requestClose}>取消</button>
            <button type="submit" className="button button-primary" disabled={uploading}>
              {uploading && <Loader2 size={16} className="spin" />}{uploading ? "正在保存…" : "保存并选用"}
            </button>
          </div>
        </form>
        {discard && <div className="material-form-actions">
          <button ref={resumeRef} type="button" className="button button-secondary" onClick={keepEditing}>继续编辑</button>
          <button type="button" className="button button-danger" onClick={onClose}>放弃上传</button>
        </div>}
      </div>
    </dialog>
  );
}
