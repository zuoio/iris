import { useEffect, useRef, useState } from "react";
import { ArrowRight, Heart, Check, ImagePlus, Loader2, Pencil, Plus, RotateCcw, Search, Trash2, X } from "lucide-react";
import { DEFAULT_GALLERY_STYLE_ID, DEFAULT_POSE_VIEW, GALLERY_FACET_LABELS, GALLERY_PAGE_SIZE, GALLERY_PAGE_SIZES, MATERIAL_LABELS } from "../../shared/gallery";
import {
  MATERIAL_CATEGORIES, type CreativeSettings, type GalleryDraftPlan, type GalleryFilterField, type GalleryFilters, type GalleryMaterial,
  type GalleryMaterialGroup, type GalleryMaterialsResponse, type MaterialCategory, type PoseImageKind,
} from "../../shared/types";
import { ClientApiError, deleteGalleryMaterial, fetchCreativeSettings, fetchGalleryMaterials, planGalleryDraft } from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import { ChoiceSelect } from "./ChoiceSelect";
import { ConfirmDialog } from "./ConfirmDialog";
import { WorkspaceTabs } from "./WorkspaceTabs";
import { MaterialUploadDialog } from "./MaterialUploadDialog";
import { MaterialAngles, MaterialPreview, MaterialThumbnail, materialChoiceLabel } from "./MaterialPreview";
import { GalleryPages } from "./GalleryPages";

const PREFS = "iris.gallery.v1";
function preferences() {
  try {
    const value = JSON.parse(localStorage.getItem(PREFS) ?? "{}");
    const strings = (items: unknown): string[] => Array.isArray(items) ? items.filter((id) => typeof id === "string") : [];
    return { adult: value.adult === true, favorites: strings(value.favorites), ids: strings(value.ids).slice(0, 3),
      pageSize: GALLERY_PAGE_SIZES.includes(value.pageSize) ? Number(value.pageSize) : GALLERY_PAGE_SIZE,
      poseImage: value.poseImage === "depth" ? "depth" as const : "model" as const,
      views: { pose: typeof value.views?.pose === "string" ? value.views.pose : "", costume: typeof value.views?.costume === "string" ? value.views.costume : "" } };
  } catch { return undefined; }
}

const TABS = MATERIAL_CATEGORIES.map((id) => ({ id, label: MATERIAL_LABELS[id] }));

const CATEGORY_COPY = {
  person: { all: "全部人像", search: "搜索发型、发色、名称或编号", primary: ["section", "hairLength"], secondary: ["hairStyle"] },
  pose: { all: "全部姿势", search: "搜索姿势名称、动作或编号（如 P001）", primary: ["system"], secondary: ["classification"] },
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

function GalleryCard({ favorite, onFavorite, group, selectedId, view, disabled, onSelect, onPreview, onEdit, onDelete }: {
  favorite: boolean; onFavorite: () => void;
  group: GalleryMaterialGroup; selectedId?: string; view?: string; disabled: boolean;
  onSelect: (item: GalleryMaterial) => void; onPreview: (item: GalleryMaterial) => void;
  onEdit: (item: GalleryMaterial) => void; onDelete: (item: GalleryMaterial) => void;
}) {
  const [activeId, setActiveId] = useState("");
  const fallback = group.variants.find(({ id }) => id === group.defaultId) ?? group.variants[0];
  const angles = group.variants.filter((item) => item.poseImage === fallback.poseImage);
  const activeAngles = view ? angles.filter((item) => item.view === view) : angles;
  const material = angles.find(({ id }) => id === activeId) ?? activeAngles.find(({ id }) => id === selectedId) ?? fallback;
  const selected = material.id === selectedId;
  const details = group.details;
  const summary = material.source === "local" ? material.description || "我的素材" : material.category === "pose"
    ? [details?.system?.[0], details?.classification?.[0]].filter(Boolean).join(" · ")
    : material.category === "costume" ? details?.collection?.[0] : group.code;
  return (
    <article className="material-card" data-category={material.category}>
      <div className="material-card-media">
        <button className="material-card-preview" type="button" aria-label={`查看大图：${materialChoiceLabel(material)}`} onClick={() => onPreview(material)}>
          <MaterialThumbnail key={material.id} material={material} />
        </button>
        <button type="button" className="material-heart" aria-pressed={favorite} onClick={onFavorite}
          aria-label={`${favorite ? "取消收藏" : "收藏"}：${group.name}`}><Heart size={16} fill={favorite ? "currentColor" : "none"} /></button>
        <button type="button" className="material-card-select" aria-pressed={selected} disabled={disabled}
          aria-label={`${selected ? "移除" : "选择"}：${materialChoiceLabel(material)}`} onClick={() => onSelect(material)}>
          {selected ? <Check size={14} /> : <Plus size={14} />}{selected ? "已选择" : "选择素材"}
        </button>
      </div>
      <div className="material-card-copy">
        <div className="material-card-heading">
          <h3 title={group.name}>{group.name}</h3>
          {material.source === "local" && <div className="material-card-actions">
            <button type="button" aria-label={`编辑素材：${material.name}`} title="编辑素材" disabled={disabled} onClick={() => onEdit(material)}><Pencil size={14} /></button>
            <button type="button" aria-label={`删除素材：${material.name}`} title="删除素材" disabled={disabled} onClick={() => onDelete(material)}><Trash2 size={14} /></button>
          </div>}
        </div>
        {summary && <p className={material.category === "person" && group.code ? "material-code" : undefined} title={summary}>{summary}</p>}
      </div>
      {angles.length > 1 && <MaterialAngles items={angles} activeId={material.id}
        onChange={(item) => setActiveId(item.id)} label={`${group.name}的视角`} />}
    </article>
  );
}

export function MaterialGallery({ creativeRevision, onUseDraft }: {
  creativeRevision: number;
  onUseDraft: (draft: GalleryDraftPlan) => void;
}) {
  const [prefs] = useState(preferences);
  const [favorites, setFavorites] = useState<string[]>(prefs?.favorites ?? []);
  const [favoritesOnly, setFavoritesOnly] = useState(false);
  const [adult, setAdult] = useState(prefs?.adult ?? false);
  const [confirmAdult, setConfirmAdult] = useState(false);
  const [pageSize, setPageSize] = useState(prefs?.pageSize ?? GALLERY_PAGE_SIZE);
  const [views, setViews] = useState(prefs?.views ?? { pose: "", costume: "" });
  // Resolve saved IDs in the first successful list response, not on every filter change.
  const pendingIds = useRef(prefs?.ids ?? []);
  const [restoring, setRestoring] = useState(Boolean(prefs?.ids.length));
  const [saveError, setSaveError] = useState(!prefs);
  const variants = useRef<Partial<Record<MaterialCategory, GalleryMaterial[]>>>({});
  const [category, setCategory] = useState<MaterialCategory>("person");
  const [query, setQuery] = useState("");
  const [offset, setOffset] = useState(0);
  const [localOnly, setLocalOnly] = useState(false);
  const [filters, setFilters] = useState<GalleryFilters>({});
  const [poseImage, setPoseImage] = useState<PoseImageKind>(prefs?.poseImage ?? "model");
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
  const [editing, setEditing] = useState<GalleryMaterial | null>(null);
  const [deleting, setDeleting] = useState<GalleryMaterial | null>(null);
  const [preparing, setPreparing] = useState(false);
  const [prepareError, setPrepareError] = useState("");
  const prepareLock = useRef(false);
  const mounted = useRef(false);
  const scrollRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    mounted.current = true;
    return () => { mounted.current = false; };
  }, []);

  useEffect(() => {
    try {
      const ids = restoring ? pendingIds.current : Object.values(selected).flatMap((item) => item ? [item.id] : []);
      localStorage.setItem(PREFS, JSON.stringify({ favorites, adult, pageSize, views, poseImage, ids }));
      setSaveError(false);
    } catch { setSaveError(true); }
  }, [selected, favorites, adult, pageSize, views, poseImage, restoring]);

  const wanted = favoritesOnly ? favorites : undefined;
  useEffect(() => {
    const controller = new AbortController();
    setLoading(true);
    setLoadError("");
    const restore = pendingIds.current.length ? pendingIds.current : undefined;
    void fetchGalleryMaterials({ category, q: query, offset, localOnly, filters, poseImage, pageSize, adult, favorites: wanted, restore }, controller.signal)
      .then((result) => {
        if (controller.signal.aborted) return;
        if (restore && result.restored) {
          const next: Partial<Record<MaterialCategory, GalleryMaterial>> = {};
          for (const group of result.restored) {
            const item = group.find((candidate) => restore.includes(candidate.id));
            if (item) { next[item.category] = item; variants.current[item.category] = group; }
          }
          setSelected(next);
          pendingIds.current = [];
          setRestoring(false);
        }
        if (offset && offset >= result.total) setOffset(Math.max(0, Math.ceil(result.total / pageSize) - 1) * pageSize);
        setData(result);
      }).catch((error: unknown) => {
        if (!isAbortError(error)) setLoadError(errorMessage(error));
      }).finally(() => { if (!controller.signal.aborted) setLoading(false); });
    return () => controller.abort();
  }, [category, query, offset, localOnly, filters, poseImage, reload, pageSize, adult, wanted]);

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
  const rememberView = (view: string, mode = poseImage) => {
    if (category === "person") return;
    setViews((current) => ({ ...current, [category]: view }));
    setFilters((current) => ({ ...current, view }));
    if (category === "pose") setPoseImage(mode);
    changePage(0);
  };
  const changeView = (view: string, mode = poseImage) => {
    rememberView(view, mode);
    const current = selected[category];
    const next = variants.current[category]?.find((v) => (!view || v.view === view) && (category !== "pose" || v.poseImage === mode));
    if (next && current?.source === "builtin") setSelected({ ...selected, [category]: next });
  };
  const select = (material: GalleryMaterial, group: GalleryMaterialGroup) => {
    variants.current[category] = group.variants;
    const activeView = category === "pose" ? filters.view || DEFAULT_POSE_VIEW : filters.view;
    if (material.view && material.id !== selected[category]?.id &&
      (material.view !== activeView || (material.poseImage && material.poseImage !== poseImage))) {
      rememberView(material.view, material.poseImage);
    }
    setPrepareError("");
    setSelected((current) => ({ ...current, [material.category]: current[material.category]?.id === material.id ? undefined : material }));
  };

  const handleUploaded = (material: GalleryMaterial) => {
    setSelected((current) => ({ ...current, [material.category]: material }));
    setPrepareError("");
    setUploadOpen(false);
    setQuery("");
    setFilters({});
    setLocalOnly(true); setFavoritesOnly(false);
    changePage(0);
    setReload((value) => value + 1);
  };

  const poseView = filters.view || DEFAULT_POSE_VIEW;
  const hasFacets = Object.entries(filters).some(([field, value]) => value && !(category === "pose" && field === "view" && value === DEFAULT_POSE_VIEW));
  const hasFilters = Boolean(query || localOnly || favoritesOnly || hasFacets);
  const setSource = (onlyMine: boolean) => {
    setLocalOnly(onlyMine);
    setFavoritesOnly(false);
    setFilters(!onlyMine && category !== "person" ? { view: views[category] } : {});
    changePage(0);
  };
  const resetFilters = () => { setQuery(""); setSource(false); setFilters({}); changeView(category === "pose" ? DEFAULT_POSE_VIEW : "", "model"); };
  const refreshLocal = (material: GalleryMaterial, remove: boolean) => {
    setSelected((current) => current[material.category]?.id === material.id
      ? { ...current, [material.category]: remove ? undefined : material } : current);
    if (remove) setFavorites((ids) => ids.filter((id) => id !== material.id));
    if (remove && data?.groups.length === 1 && data.groups[0].id === material.id && offset > 0) changePage(offset - pageSize);
    setPrepareError("");
    setReload((value) => value + 1);
  };
  const chosen = MATERIAL_CATEGORIES.flatMap((id) => { const material = selected[id]; return material ? [material] : []; });
  const handleNext = async () => {
    if (prepareLock.current || !chosen.length || !settings) return;
    prepareLock.current = true;
    setPreparing(true);
    setPrepareError("");
    try {
      const draft = await planGalleryDraft({ materialIds: chosen.map(({ id }) => id), styleId: styleId || null });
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
    if (field === "view") { changeView(value); return; }
    setFilters((current) => ({ ...current, [field]: value }));
    changePage(0);
  };

  return (
    <section className="material-gallery" aria-label="素材图库">
      <div className="material-scroll" ref={scrollRef}>
        <header className="material-toolbar">
          <div className="material-tab-row">
            <WorkspaceTabs id="material-tabs" label="素材类别" choices={TABS} active={category} onSelect={(next) => {
              if (next === category) return;
              setCategory(next); setData(null); setQuery(""); setLocalOnly(selected[next]?.source === "local"); setFavoritesOnly(false);
              setFilters(next === "person" || selected[next]?.source === "local" ? {} : { view: views[next] }); changePage(0); setUploadOpen(false);
            }} />
            <button type="button" className="button button-secondary material-upload-toggle" disabled={preparing || restoring}
              aria-haspopup="dialog" title={`上传${MATERIAL_LABELS[category]}素材`} onClick={() => setUploadOpen(true)}>
              <ImagePlus size={16} />上传素材
            </button>
          </div>
          <div className="material-filters">
            <div className="material-search-row">
              <label className="material-search"><Search size={16} /><input type="search" aria-label="搜索素材" placeholder={copy.search}
                maxLength={100} value={query} onChange={(event) => { changePage(0); setQuery(event.target.value); }} /></label>
            </div>
            {!localOnly && copy.secondary.map((field) => {
              const options = data?.options[field] ?? [];
              const active = filters[field] ?? "";
              if (!options.length && !active) return null;
              const label = GALLERY_FACET_LABELS[field];
              const values = active && !options.includes(active) ? [active, ...options] : options;
              return <ChoiceSelect key={field} label={label} value={active} onChange={(value) => setFacet(field, value)}
                options={[{ value: "", label: `全部${label}` }, ...values.map((value) => ({ value, label: value }))]} />;
            })}
            {category === "pose" && !localOnly && data?.builtinStatus === "ready" && (
              <div className="material-pose-controls">
                <div className="material-segments material-view-filter" role="group" aria-label="视角">
                  {[...new Set([DEFAULT_POSE_VIEW, ...(data.options.view ?? []), poseView])].map((option) =>
                    <button type="button" key={option} aria-pressed={poseView === option} onClick={() => setFacet("view", option)}>{option}</button>)}
                </div>
                <div className="material-segments material-pose-mode" role="group" aria-label="姿势图类型">
                  {(["model", "depth"] as const).map((kind) => <button type="button" key={kind} aria-pressed={poseImage === kind}
                    onClick={() => { changeView(poseView, kind); }}>{kind === "depth" ? "深度" : "白模"}</button>)}
                </div>
              </div>
            )}
            <button type="button" className="material-reset" onClick={resetFilters} disabled={!hasFilters && (category !== "pose" || poseImage !== "depth")}><RotateCcw size={14} />重置</button>
          </div>
          <div className="material-pills" role="group" aria-label="素材选项">
            <button type="button" aria-pressed={!localOnly && !favoritesOnly && !hasFacets} onClick={() => setSource(false)}>{copy.all}</button>
            <button type="button" aria-pressed={localOnly} onClick={() => setSource(true)}>我的素材</button>
            <button type="button" aria-pressed={favoritesOnly} onClick={() => { setLocalOnly(false); setFavoritesOnly(!favoritesOnly); changePage(0); }}>我的收藏</button>
            <button type="button" role="switch" aria-checked={adult} disabled={preparing || restoring} onClick={() => {
              if (!adult) { setConfirmAdult(true); return; }
              pendingIds.current = chosen.map((item) => item.id);
              setRestoring(chosen.length > 0);
              setAdult(false); setData(null); setSelected({}); setQuery("");
              setFilters(category === "person" || localOnly ? {} : { view: views[category] }); changePage(0);
            }}>18+ 敏感素材</button>
            <div className="material-categories">
              {copy.primary.flatMap((field) => orderedOptions(field, data?.options[field]).map((option) => {
                const active = !localOnly && filters[field] === option;
                return <button type="button" key={`${field}:${option}`} aria-pressed={active} onClick={() => setFacet(field, active ? "" : option)}>
                  {field === "section" && option === "造型氛围" ? "氛围素材" : option}
                </button>;
              }))}
            </div>
            <span className="material-count" role="status">{loading ? "正在加载…" : data && !loadError ? `${data.total.toLocaleString("zh-CN")} 项素材` : ""}</span>
          </div>
          {saveError && <p role="alert">无法保存图库偏好，请检查浏览器存储权限。</p>}
        </header>
        <div role="tabpanel" id="material-tabs-panel" aria-labelledby={`material-tabs-${category}`}>
          {!localOnly && data?.builtinStatus && data.builtinStatus !== "ready" && (
            <p className="material-notice">{data.builtinStatus === "unconfigured" ? "尚未安装预置素材目录。" : "预置素材目录不可用，请检查服务端索引与元数据配置。"} 仍可上传并使用自己的素材。</p>
          )}
          {loading ? <p className="material-empty" role="status"><Loader2 size={18} className="spin" />正在加载素材…</p>
            : loadError ? <div className="material-empty"><p role="alert">{loadError}</p><button type="button" className="button button-secondary" onClick={() => setReload((value) => value + 1)}>重试</button></div>
            : !data?.groups.length ? <p className="material-empty">{favoritesOnly && !favorites.length ? "还没有收藏，点击卡片右上角的爱心即可收藏。" : localOnly && !query ? "这个分类还没有你的素材，可上传图片。" : hasFilters ? "没有符合筛选条件的素材。" : category === "pose" && poseImage === "depth" ? "没有可用的姿势深度图。" : "这里还没有素材，可上传自己的图片。"}</p>
            : <>
              <div className="material-grid">
                {data.groups.map((group) => <GalleryCard key={`${group.id}:${group.defaultId}`} group={group} view={category === "pose" ? poseView : filters.view}
                  favorite={favorites.includes(group.id)} onFavorite={() => setFavorites((ids) => ids.includes(group.id) ? ids.filter((id) => id !== group.id) : [...ids, group.id])}
                  selectedId={selected[category]?.id} disabled={preparing} onSelect={(item) => select(item, group)}
                  onEdit={setEditing} onDelete={setDeleting} onPreview={(initial) => setPreview({ group, initial })} />)}
              </div>
              <GalleryPages total={data.total} offset={offset} size={pageSize} onPage={changePage} onSize={(size) => { setPageSize(size); changePage(0); }} />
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
          <div className="material-style-picker">画风预设
            <ChoiceSelect label="画风预设" value={styleId ?? ""} disabled={!settings || preparing}
              onChange={(value) => { setStyleId(value); setPrepareError(""); }}
              options={[{ value: "", label: "无预设（跟随参考图）" }, ...(settings?.styles ?? []).map(({ id, name }) => ({ value: id, label: name }))]} />
          </div>
          <button type="button" className="button button-primary" disabled={!chosen.length || !settings || preparing}
            onClick={() => void handleNext()}>{preparing ? "正在准备…" : "下一步"}{preparing ? <Loader2 className="spin" size={16} /> : <ArrowRight size={16} />}</button>
        </div>
        {settingsError ? <div className="material-error" role="alert">{settingsError} <button type="button" onClick={() => setReloadStyles((value) => value + 1)}>重试</button></div>
          : prepareError ? <p className="material-error" role="alert">{prepareError}</p>
          : null}
      </footer>
      <ConfirmDialog open={confirmAdult} title="开启 18+ 敏感素材？" description="图库可能包含成人向姿势和服饰。请确认你已年满 18 岁，并愿意查看这些内容。此选择将保存在本浏览器。"
        tone="default" confirmLabel="我已满 18 岁，开启" onClose={() => setConfirmAdult(false)} onConfirm={() => { setAdult(true); changePage(0); }} />
      {uploadOpen && <MaterialUploadDialog category={category} onSaved={handleUploaded} onClose={() => setUploadOpen(false)} />}
      {editing && <MaterialUploadDialog category={editing.category} material={editing}
        onSaved={(material) => { refreshLocal(material, false); setEditing(null); }} onClose={() => setEditing(null)} />}
      <ConfirmDialog open={Boolean(deleting)} title="删除素材？" description={`「${deleting?.name ?? ""}」将从素材图库移除，已使用的参考图不会受影响。`}
        onClose={() => setDeleting(null)} onConfirm={async () => {
          if (!deleting) return;
          await deleteGalleryMaterial(deleting.id);
          refreshLocal(deleting, true);
        }} />
      {preview && <MaterialPreview group={preview.group} initial={preview.initial} selectedId={selected[category]?.id} disabled={preparing}
        onClose={() => setPreview(null)} onSelect={(item) => { select(item, preview.group); setPreview(null); }} />}
    </section>
  );
}
