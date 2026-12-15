import { useEffect, useRef, useState, type FormEvent } from "react";
import { ArrowLeft, ArrowRight, Check, Expand, ImagePlus, Loader2, Plus, RotateCcw, Search, X } from "lucide-react";
import { DEFAULT_GALLERY_STYLE_ID, GALLERY_FACET_LABELS, GALLERY_PAGE_SIZE, MATERIAL_DESCRIPTION_LIMIT, MATERIAL_LABELS } from "../../shared/gallery";
import {
  MATERIAL_CATEGORIES, type CreativeSettings, type GalleryDraft, type GalleryFilterField, type GalleryFilters, type GalleryMaterial,
  type GalleryMaterialGroup, type GalleryMaterialsResponse, type MaterialCategory, type PoseImageKind,
} from "../../shared/types";
import { ClientApiError, fetchCreativeSettings, fetchGalleryMaterials, prepareGalleryDraft, uploadGalleryMaterial } from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import { WorkspaceTabs } from "./WorkspaceTabs";
import { MaterialAngles, MaterialPreview, MaterialThumbnail, materialChoiceLabel } from "./MaterialPreview";

const TABS = MATERIAL_CATEGORIES.map((id) => ({ id, label: MATERIAL_LABELS[id] }));

const CATEGORY_COPY = {
  person: { all: "全部人像", search: "搜索发型、发色、名称或编号", primary: ["section", "hairLength"], secondary: ["hairStyle"] },
  pose: { all: "全部姿势", search: "搜索姿势名称、动作或编号（如 P001）", primary: ["system"], secondary: ["classification", "view"] },
  costume: { all: "全部服饰", search: "搜索穿搭、颜色、材质或编号", primary: ["classification"], secondary: ["collection", "tag", "view"] },
} satisfies Record<MaterialCategory, { all: string; search: string; primary: GalleryFilterField[]; secondary: GalleryFilterField[] }>;

const PRIMARY_ORDER: Partial<Record<GalleryFilterField, readonly string[]>> = {
  section: ["正脸参考", "造型氛围"],
  hairLength: ["短发", "中发", "中长发", "长发"],
  system: ["全身单人・标准系", "上半身单人", "全身单人・性感系", "双人缠绵"],
  classification: ["春季穿搭", "夏季穿搭", "秋季穿搭", "冬季穿搭"],
};

function orderedOptions(field: GalleryFilterField, options: string[] = []) {
  const order = PRIMARY_ORDER[field] ?? [];
  return [...order.filter((item) => options.includes(item)), ...options.filter((item) => !order.includes(item))];
}

function GalleryCard({ group, selectedId, view, disabled, onSelect, onPreview }: {
  group: GalleryMaterialGroup; selectedId?: string; view?: string; disabled: boolean;
  onSelect: (item: GalleryMaterial) => void; onPreview: (item: GalleryMaterial) => void;
}) {
  const [activeId, setActiveId] = useState("");
  const fallback = group.variants.find(({ id }) => id === group.defaultId) ?? group.variants[0];
  const angles = group.variants.filter((item) => item.poseImage === fallback.poseImage);
  const activeAngles = view ? angles.filter((item) => item.view === view) : angles;
  const material = angles.find(({ id }) => id === activeId) ?? activeAngles.find(({ id }) => id === selectedId) ?? fallback;
  const selected = material.id === selectedId;
  const details = group.details;
  const badge = material.category === "person" ? details?.section?.[0] : group.code;
  const corner = material.category === "person" ? details?.hairLength?.[0] : material.view || details?.classification?.[0];
  const summary = material.source === "local" ? material.description || "我的素材" : material.category === "pose"
    ? [details?.system?.[0], details?.classification?.[0]].filter(Boolean).join(" · ")
    : material.category === "costume" ? details?.collection?.[0] : group.code;
  return (
    <article className="material-card" data-category={material.category} data-source={material.source} data-selected={selected || undefined}>
      <div className="material-card-media">
        <button className="material-card-preview" type="button" aria-label={`查看大图：${materialChoiceLabel(material)}`} onClick={() => onPreview(material)}>
          <MaterialThumbnail key={material.id} material={material} />
          <span className="material-card-expand" aria-hidden="true"><Expand size={15} /></span>
        </button>
        {badge && <span className="material-card-badge">{badge}</span>}
        {corner && <span className="material-card-badge is-corner">{corner}</span>}
        <button type="button" className="material-card-select" aria-pressed={selected} disabled={disabled}
          aria-label={`${selected ? "移除" : "选择"}：${materialChoiceLabel(material)}`} onClick={() => onSelect(material)}>
          {selected ? <Check size={14} /> : <Plus size={14} />}{selected ? "已选择" : "选择素材"}
        </button>
      </div>
      <div className="material-card-copy">
        <h3 title={group.name}>{group.name}</h3>
        {summary && <p className={material.category === "person" && group.code ? "material-code" : undefined} title={summary}>{summary}</p>}
        {details?.tag?.length ? <div className="material-card-tags">{details.tag.slice(0, 4).map((tag) => <span key={tag}>{tag}</span>)}</div> : null}
      </div>
      {angles.length > 1 && <MaterialAngles items={angles} activeId={material.id}
        onChange={(item) => setActiveId(item.id)} label={`${group.name}的视角`} />}
    </article>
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
  const [filters, setFilters] = useState<GalleryFilters>({});
  const [poseImage, setPoseImage] = useState<PoseImageKind>("model");
  const [preview, setPreview] = useState<{ group: GalleryMaterialGroup; initial: GalleryMaterial } | null>(null);
  const [reload, setReload] = useState(0);
  const [reloadStyles, setReloadStyles] = useState(0);
  const [data, setData] = useState<GalleryMaterialsResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [settings, setSettings] = useState<CreativeSettings | null>(null);
  const [settingsError, setSettingsError] = useState("");
  const [styleId, setStyleId] = useState<string>();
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
    void fetchGalleryMaterials({ category, q: query, offset, localOnly, filters, poseImage }, controller.signal)
      .then(setData).catch((error: unknown) => {
        if (!isAbortError(error)) setLoadError(errorMessage(error));
      }).finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [category, query, offset, localOnly, filters, poseImage, reload]);

  useEffect(() => {
    const controller = new AbortController();
    setSettingsError("");
    void fetchCreativeSettings(controller.signal).then((next) => {
      setSettings(next);
      setStyleId((current) => {
        const choice = current ?? DEFAULT_GALLERY_STYLE_ID;
        return next.styles.some(({ id }) => id === choice) ? choice : "";
      });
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
      setFilters({});
      setPoseImage("model");
      changePage(0);
      setReload((value) => value + 1);
    } catch (error) { if (mounted.current) setUploadError(errorMessage(error)); }
    finally { uploadLock.current = false; if (mounted.current) setUploading(false); }
  };

  const hasFacets = Object.values(filters).some(Boolean);
  const hasFilters = Boolean(query || localOnly || hasFacets);
  const setSource = (onlyMine: boolean) => {
    setLocalOnly(onlyMine);
    setFilters({});
    if (onlyMine) setPoseImage("model");
    changePage(0);
  };
  const resetFilters = () => { setQuery(""); setSource(false); };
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

  const copy = CATEGORY_COPY[category];
  const setFacet = (field: GalleryFilterField, value: string) => {
    setLocalOnly(false);
    setFilters((current) => ({ ...current, [field]: value }));
    changePage(0);
  };

  return (
    <section className="material-gallery" aria-label="素材图库">
      <div className="material-scroll" ref={scrollRef}>
        <header className="material-toolbar">
          <div className="material-tab-row">
            <WorkspaceTabs id="material-tabs" label="素材类别" choices={TABS} active={category} onSelect={(next) => {
              if (uploadLock.current || next === category) return;
              setCategory(next); setData(null); setPoseImage("model"); resetFilters(); setUploadOpen(false); setUploadError("");
            }} />
            <button type="button" className="button button-secondary material-upload-toggle" disabled={uploading || preparing}
              aria-expanded={uploadOpen} title={`上传${MATERIAL_LABELS[category]}素材`} onClick={() => { setUploadOpen(!uploadOpen); setUploadError(""); }}>
              <ImagePlus size={16} />上传素材
            </button>
          </div>
          <div className="material-filters">
            <div className="material-search-row">
              <label className="material-search"><Search size={16} /><input type="search" aria-label="搜索素材" placeholder={copy.search}
                maxLength={100} value={query} onChange={(event) => { changePage(0); setQuery(event.target.value); }} /></label>
              {category === "pose" && !localOnly && data?.builtinStatus === "ready" && (
                <div className="material-segments material-pose-mode" role="group" aria-label="姿势图类型">
                  {(["model", "depth"] as const).map((kind) => <button type="button" key={kind} aria-pressed={poseImage === kind}
                    onClick={() => { setPoseImage(kind); changePage(0); }}>{kind === "depth" ? "深度图" : "白模"}</button>)}
                </div>
              )}
            </div>
            {!localOnly && copy.secondary.map((field) => {
              const options = data?.options[field] ?? [];
              const active = filters[field] ?? "";
              if (!options.length && !active) return null;
              const label = GALLERY_FACET_LABELS[field];
              if (category === "pose" && field === "view") return <div key={field} className="material-segments material-view-filter" role="group" aria-label={label}>
                {["", ...options].map((option) => <button type="button" key={option} aria-pressed={active === option}
                  onClick={() => setFacet(field, option)}>{option || "全部视角"}</button>)}
              </div>;
              return <select key={field} aria-label={label} value={active} onChange={(event) => setFacet(field, event.target.value)}>
                <option value="">全部{label}</option>
                {active && !options.includes(active) && <option>{active}</option>}
                {options.map((option) => <option key={option}>{option}</option>)}
              </select>;
            })}
            <button type="button" className="material-reset" onClick={resetFilters} disabled={!hasFilters}><RotateCcw size={14} />重置</button>
          </div>
          <div className="material-pills" role="group" aria-label="素材选项">
            <button type="button" aria-pressed={!localOnly && !hasFacets} onClick={() => setSource(false)}>{copy.all}</button>
            <button type="button" aria-pressed={localOnly} onClick={() => setSource(true)}>我的素材</button>
            {copy.primary.flatMap((field) => orderedOptions(field, data?.options[field]).map((option) => {
              const active = !localOnly && filters[field] === option;
              return <button type="button" key={`${field}:${option}`} aria-pressed={active} onClick={() => setFacet(field, active ? "" : option)}>
                {field === "section" && option === "造型氛围" ? "氛围素材" : option}
              </button>;
            }))}
            <span className="material-count" role="status">{loading ? "正在加载…" : data && !loadError ? `${data.total.toLocaleString("zh-CN")} 项素材` : ""}</span>
          </div>
        </header>
        <div role="tabpanel" id="material-tabs-panel" aria-labelledby={`material-tabs-${category}`}>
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
            : !data?.groups.length ? <p className="material-empty">{localOnly && !query ? "这个分类还没有你的素材，可上传图片。" : hasFilters ? "没有符合筛选条件的素材。" : poseImage === "depth" ? "没有可用的姿势深度图。" : "这里还没有素材，可上传自己的图片。"}</p>
            : <>
              <div className="material-grid">
                {data.groups.map((group) => <GalleryCard key={`${group.id}:${group.defaultId}`} group={group} view={filters.view}
                  selectedId={selected[category]?.id} disabled={preparing} onSelect={select}
                  onPreview={(initial) => setPreview({ group, initial })} />)}
              </div>
              {data.total > GALLERY_PAGE_SIZE && <nav className="material-pages" aria-label="素材分页">
                <button type="button" className="icon-button" aria-label="上一页" disabled={offset === 0} onClick={() => changePage(offset - GALLERY_PAGE_SIZE)}><ArrowLeft size={16} /></button>
                <span>{Math.floor(offset / GALLERY_PAGE_SIZE) + 1} / {Math.ceil(data.total / GALLERY_PAGE_SIZE)} 页</span>
                <button type="button" className="icon-button" aria-label="下一页" disabled={offset + GALLERY_PAGE_SIZE >= data.total} onClick={() => changePage(offset + GALLERY_PAGE_SIZE)}><ArrowRight size={16} /></button>
              </nav>}
            </>}
        </div>
      </div>
      <footer className="material-footer">
        <div className="material-selection" aria-label="已选素材">
          {MATERIAL_CATEGORIES.map((id) => { const item = selected[id]; return <span key={id} className="material-chip">
            {item ? <button type="button" disabled={preparing} onClick={() => setSelected((current) => ({ ...current, [id]: undefined }))}
              aria-label={`移除${MATERIAL_LABELS[id]}：${materialChoiceLabel(item)}`} title={materialChoiceLabel(item)}>
              <span className="material-chip-image"><MaterialThumbnail key={item.id} material={item} /></span><span><strong>{MATERIAL_LABELS[id]}</strong><small>{materialChoiceLabel(item)}</small></span><X size={13} />
            </button> : <span><span className="material-chip-image is-empty"><Plus size={14} /></span><span><strong>{MATERIAL_LABELS[id]}</strong><small>未选择</small></span></span>}
          </span>; })}
        </div>
        <div className="material-next-row">
          <label>画风预设<select aria-label="画风预设" value={styleId ?? ""} disabled={!settings || preparing} onChange={(event) => { setStyleId(event.target.value); setPrepareError(""); }}>
            <option value="">无预设（跟随参考图）</option>
            {settings?.styles.map((style) => <option key={style.id} value={style.id}>{style.name}</option>)}
          </select></label>
          <button type="button" className="button button-primary" disabled={!chosen.length || !settings || preparing || uploading}
            onClick={() => void handleNext()}>{preparing ? "正在准备…" : "下一步"}{preparing ? <Loader2 className="spin" size={16} /> : <ArrowRight size={16} />}</button>
        </div>
        {settingsError ? <div className="material-error" role="alert">{settingsError} <button type="button" onClick={() => setReloadStyles((value) => value + 1)}>重试</button></div>
          : prepareError ? <p className="material-error" role="alert">{prepareError}</p>
          : <p className="material-footnote">每类可选一张。下一步只填充新的创作草稿，不会提交生成。</p>}
      </footer>
      {preview && <MaterialPreview group={preview.group} initial={preview.initial} selectedId={selected[category]?.id} disabled={preparing}
        onClose={() => setPreview(null)} onSelect={(item) => { select(item); setPreview(null); }} />}
    </section>
  );
}
