import { useEffect, useRef, useState, type FormEvent } from "react";
import { ArrowLeft, ArrowRight, Check, ImageOff, ImagePlus, Loader2, Search, X } from "lucide-react";
import { GALLERY_PAGE_SIZE, MATERIAL_DESCRIPTION_LIMIT, MATERIAL_LABELS } from "../../shared/gallery";
import {
  MATERIAL_CATEGORIES, type CreativeSettings, type GalleryDraft, type GalleryMaterial,
  type GalleryMaterialsResponse, type MaterialCategory,
} from "../../shared/types";
import { ClientApiError, fetchCreativeSettings, fetchGalleryMaterials, prepareGalleryDraft, uploadGalleryMaterial } from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import { WorkspaceTabs } from "./WorkspaceTabs";

const TABS = MATERIAL_CATEGORIES.map((id) => ({ id, label: MATERIAL_LABELS[id] }));

function GalleryCard({ material, selected, disabled, onSelect }: { material: GalleryMaterial; selected: boolean; disabled: boolean; onSelect: () => void }) {
  const [failed, setFailed] = useState(false);
  return (
    <button type="button" className="material-card" disabled={disabled} aria-pressed={selected} onClick={onSelect}>
      <span className="material-card-media">
        {failed ? <span className="material-image-error"><ImageOff size={21} />图片暂不可用</span>
          : <img src={material.thumbnailUrl} loading="lazy" decoding="async" referrerPolicy="no-referrer" alt="" onError={() => setFailed(true)} />}
        {selected && <span className="material-card-check"><Check size={15} /></span>}
      </span>
      <span className="material-card-copy">
        <strong>{material.name}</strong>
        <small>{material.description || (material.source === "local" ? "我的素材" : "预置素材")}</small>
      </span>
    </button>
  );
}

export function MaterialGallery({ creativeRevision, onUseDraft }: {
  creativeRevision: number;
  onUseDraft: (draft: GalleryDraft) => void;
}) {
  const [category, setCategory] = useState<MaterialCategory>("person");
  const [query, setQuery] = useState("");
  const [offset, setOffset] = useState(0);
  const [localOnly, setLocalOnly] = useState(false);
  const [showSensitive, setShowSensitive] = useState(false);
  const [reload, setReload] = useState(0);
  const [reloadStyles, setReloadStyles] = useState(0);
  const [data, setData] = useState<GalleryMaterialsResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [settings, setSettings] = useState<CreativeSettings | null>(null);
  const [settingsError, setSettingsError] = useState("");
  const [styleId, setStyleId] = useState("");
  const [selected, setSelected] = useState<Partial<Record<MaterialCategory, GalleryMaterial>>>({});
  const [uploadOpen, setUploadOpen] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [uploadError, setUploadError] = useState("");
  const [preparing, setPreparing] = useState(false);
  const [prepareError, setPrepareError] = useState("");
  const uploadLock = useRef(false);
  const prepareLock = useRef(false);
  const mounted = useRef(false);
  const scrollRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    mounted.current = true;
    return () => { mounted.current = false; };
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    setLoading(true);
    setLoadError("");
    void fetchGalleryMaterials({ category, q: query, offset, localOnly, showSensitive }, controller.signal)
      .then(setData).catch((error: unknown) => {
        if (!isAbortError(error)) setLoadError(errorMessage(error));
      }).finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [category, query, offset, localOnly, showSensitive, reload]);

  useEffect(() => {
    const controller = new AbortController();
    setSettingsError("");
    void fetchCreativeSettings(controller.signal).then((next) => {
      setSettings(next);
      setStyleId((current) => next.styles.some(({ id }) => id === current) ? current : "");
    }).catch((error: unknown) => {
      if (!isAbortError(error)) setSettingsError(errorMessage(error));
    });
    return () => controller.abort();
  }, [creativeRevision, reloadStyles]);

  const changePage = (pageOffset: number) => {
    setOffset(pageOffset);
    scrollRef.current?.scrollTo(0, 0);
  };
  const select = (material: GalleryMaterial) => {
    setPrepareError("");
    setSelected((current) => ({ ...current, [material.category]: current[material.category]?.id === material.id ? undefined : material }));
  };

  const handleUpload = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (uploadLock.current) return;
    const form = new FormData(event.currentTarget);
    const file = form.get("image");
    if (!(file instanceof File) || !file.size) { setUploadError("请选择一张要保存的图片。"); return; }
    uploadLock.current = true;
    setUploading(true);
    setUploadError("");
    try {
      const name = String(form.get("name") ?? "").trim() || file.name.replace(/\.[^.]+$/, "").slice(0, 60);
      const material = await uploadGalleryMaterial(file, category, name, String(form.get("description") ?? ""));
      if (!mounted.current) return;
      setSelected((current) => ({ ...current, [material.category]: material }));
      setPrepareError("");
      setUploadOpen(false);
      setQuery("");
      changePage(0);
      setReload((value) => value + 1);
    } catch (error) { if (mounted.current) setUploadError(errorMessage(error)); }
    finally { uploadLock.current = false; if (mounted.current) setUploading(false); }
  };

  const chosen = MATERIAL_CATEGORIES.flatMap((id) => { const material = selected[id]; return material ? [material] : []; });
  const handleNext = async () => {
    if (prepareLock.current || !chosen.length || !settings) return;
    prepareLock.current = true;
    setPreparing(true);
    setPrepareError("");
    try {
      const draft = await prepareGalleryDraft({ materialIds: chosen.map(({ id }) => id), styleId: styleId || null });
      if (mounted.current) onUseDraft(draft);
    } catch (error) {
      if (!mounted.current) return;
      setPrepareError(errorMessage(error));
      if (error instanceof ClientApiError && error.code === "STYLE_NOT_FOUND") setReloadStyles((value) => value + 1);
    } finally { prepareLock.current = false; if (mounted.current) setPreparing(false); }
  };

  return (
    <section className="material-gallery" aria-label="素材图库">
      <div className="material-toolbar">
        <div className="material-toolbar-top">
          <WorkspaceTabs id="material-tabs" label="素材类别" choices={TABS} active={category} onSelect={(next) => {
            if (uploadLock.current) return;
            setCategory(next); setQuery(""); changePage(0); setUploadOpen(false); setUploadError("");
          }} />
          <button type="button" className="button button-secondary material-upload-toggle" disabled={uploading || preparing}
            aria-expanded={uploadOpen} onClick={() => { setUploadOpen(!uploadOpen); setUploadError(""); }}>
            <ImagePlus size={16} />上传素材
          </button>
        </div>
        <div className="material-filters">
          <label className="material-search"><Search size={16} /><input type="search" aria-label="搜索素材" placeholder="按名称或描述搜索"
            maxLength={100} value={query} onChange={(event) => { changePage(0); setQuery(event.target.value); }} /></label>
          <label className="material-filter-check"><input type="checkbox" checked={localOnly} onChange={(event) => {
            setLocalOnly(event.target.checked); changePage(0);
          }} />仅我的素材</label>
          {!localOnly && data?.builtinStatus === "ready" && (
            <label className="material-filter-check"><input type="checkbox" role="switch" checked={showSensitive} onChange={(event) => {
              setShowSensitive(event.target.checked); changePage(0);
              if (!event.target.checked) setSelected((current) => Object.fromEntries(Object.entries(current).filter(([, item]) => !item?.sensitive)));
            }} />显示敏感素材</label>
          )}
        </div>
      </div>
      <div className="material-scroll" ref={scrollRef} role="tabpanel" id="material-tabs-panel" aria-labelledby={`material-tabs-${category}`}>
        {uploadOpen && (
          <form className="material-upload" onSubmit={(event) => void handleUpload(event)}>
            <h3>添加到「{MATERIAL_LABELS[category]}」</h3>
            <p>原图保存在本机，后续可重复用作参考图。单张不超过 20 MiB。</p>
            <label>图片<input name="image" type="file" required disabled={uploading} accept="image/png,image/jpeg,image/webp,image/gif" /></label>
            <label>名称（可选）<input name="name" disabled={uploading} maxLength={60} placeholder="留空则使用文件名" /></label>
            <label>提示词描述（可选）<textarea name="description" disabled={uploading} maxLength={MATERIAL_DESCRIPTION_LIMIT} rows={2}
              placeholder="描述希望保留的特征，可在模板里引用" /></label>
            {uploadError && <p className="material-error" role="alert">{uploadError}</p>}
            <div className="material-form-actions">
              <button type="button" className="button button-secondary" disabled={uploading} onClick={() => setUploadOpen(false)}>取消</button>
              <button type="submit" className="button button-primary" disabled={uploading}>{uploading ? "正在保存…" : "保存并选用"}</button>
            </div>
          </form>
        )}
        {!localOnly && data?.builtinStatus && data.builtinStatus !== "ready" && (
          <p className="material-notice">{data.builtinStatus === "unconfigured" ? "尚未安装预置素材目录。" : "预置素材目录不可用，请检查服务端索引与元数据配置。"} 仍可上传并使用自己的素材。</p>
        )}
        {loading ? <p className="material-empty" role="status"><Loader2 size={18} className="spin" />正在加载素材…</p>
          : loadError ? <div className="material-empty"><p role="alert">{loadError}</p><button type="button" className="button button-secondary" onClick={() => setReload((value) => value + 1)}>重试</button></div>
          : !data?.materials.length ? <p className="material-empty">{query ? "没有符合搜索条件的素材。" : "这里还没有素材，可上传自己的图片。"}</p>
          : <>
            <div className="material-grid">
              {data.materials.map((material) => <GalleryCard key={material.id} material={material}
                selected={selected[category]?.id === material.id} disabled={preparing} onSelect={() => select(material)} />)}
            </div>
            {data.total > GALLERY_PAGE_SIZE && <nav className="material-pages" aria-label="素材分页">
              <button type="button" className="icon-button" aria-label="上一页" disabled={offset === 0} onClick={() => changePage(offset - GALLERY_PAGE_SIZE)}><ArrowLeft size={16} /></button>
              <span>{Math.floor(offset / GALLERY_PAGE_SIZE) + 1} / {Math.ceil(data.total / GALLERY_PAGE_SIZE)} 页</span>
              <button type="button" className="icon-button" aria-label="下一页" disabled={offset + GALLERY_PAGE_SIZE >= data.total} onClick={() => changePage(offset + GALLERY_PAGE_SIZE)}><ArrowRight size={16} /></button>
            </nav>}
          </>}
      </div>
      <footer className="material-footer">
        <div className="material-selection" aria-label="已选素材">
          {MATERIAL_CATEGORIES.map((id) => <span key={id} className="material-chip">
            {selected[id] ? <button type="button" disabled={preparing} onClick={() => setSelected((current) => ({ ...current, [id]: undefined }))}
              aria-label={`移除${MATERIAL_LABELS[id]}：${selected[id]?.name}`} title={selected[id]?.name}>
              <span>{MATERIAL_LABELS[id]}：{selected[id]?.name}</span><X size={13} />
            </button> : <span>{MATERIAL_LABELS[id]}未选</span>}
          </span>)}
        </div>
        <div className="material-next-row">
          <label>画风预设<select aria-label="画风预设" value={styleId} disabled={!settings || preparing} onChange={(event) => { setStyleId(event.target.value); setPrepareError(""); }}>
            <option value="">跟随参考图</option>
            {settings?.styles.map((style) => <option key={style.id} value={style.id}>{style.name}</option>)}
          </select></label>
          <button type="button" className="button button-primary" disabled={!chosen.length || !settings || preparing || uploading}
            onClick={() => void handleNext()}>{preparing ? "正在准备…" : "下一步"}{preparing ? <Loader2 className="spin" size={16} /> : <ArrowRight size={16} />}</button>
        </div>
        {settingsError ? <div className="material-error" role="alert">{settingsError} <button type="button" onClick={() => setReloadStyles((value) => value + 1)}>重试</button></div>
          : prepareError ? <p className="material-error" role="alert">{prepareError}</p>
          : <p className="material-footnote">每类可选一张。下一步只填充新的创作草稿，不会提交生成。</p>}
      </footer>
    </section>
  );
}
