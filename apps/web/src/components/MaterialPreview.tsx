import { useState } from "react";
import { Check, ImageOff, Plus } from "lucide-react";
import { GALLERY_FACET_LABELS, GALLERY_FACETS, MATERIAL_LABELS } from "../../shared/gallery";
import type { GalleryMaterial, GalleryMaterialGroup, PoseImageKind } from "../../shared/types";
import { ImageViewer } from "./ImageViewer";

export function materialChoiceLabel(value: GalleryMaterial) {
  return value.poseImage === "depth" ? `${value.name} · 深度图` : value.name;
}

export function MaterialThumbnail({ material }: { material: GalleryMaterial }) {
  const [failed, setFailed] = useState(false);
  return failed ? <span className="material-image-error"><ImageOff size={18} /></span>
    : <img src={material.thumbnailUrl} loading="lazy" decoding="async" referrerPolicy="no-referrer" alt="" onError={() => setFailed(true)} />;
}

export function MaterialAngles({ items, activeId, onChange, label }: {
  items: GalleryMaterial[]; activeId: string; onChange: (item: GalleryMaterial) => void; label: string;
}) {
  return (
    <div className="material-angles" role="group" aria-label={label}>
      {items.map((item) => (
        <button type="button" key={item.id} aria-pressed={item.id === activeId} aria-label={item.view || item.name} onClick={() => onChange(item)}>
          <span className="material-angle-image"><MaterialThumbnail material={item} /></span>
          <span>{item.view || item.name}</span>
        </button>
      ))}
    </div>
  );
}

export function MaterialPreview({ group, initial, selectedId, disabled, onSelect, onClose }: {
  group: GalleryMaterialGroup; initial: GalleryMaterial; selectedId?: string; disabled: boolean;
  onSelect: (value: GalleryMaterial) => void; onClose: () => void;
}) {
  const [value, setValue] = useState(initial);
  const mode = value.poseImage;
  const angles = group.variants.filter((item) => item.poseImage === mode);
  const modes = (["model", "depth"] as const).filter((kind) => group.variants.some((item) => item.poseImage === kind));
  const selected = value.id === selectedId;
  const changeMode = (kind: PoseImageKind) => {
    const variants = group.variants.filter((item) => item.poseImage === kind);
    const next = variants.find((item) => item.view === value.view) ?? variants[0];
    if (next) setValue(next);
  };
  const rows = GALLERY_FACETS[value.category].flatMap((key) => {
    const entries = key === "view" ? (value.view ? [value.view] : []) : group.details?.[key];
    return entries?.length ? [{ label: GALLERY_FACET_LABELS[key], entries }] : [];
  });
  return (
    <ImageViewer image={{ id: value.id, url: value.originalUrl, alt: materialChoiceLabel(value) }} title="素材详情" eyebrow="REFERENCE" onClose={onClose}
      actions={<button type="button" className="button button-primary lightbox-download" disabled={disabled || selected} onClick={() => onSelect(value)}>
        {selected ? <Check size={16} /> : <Plus size={16} />}{selected ? "已选择此素材" : "选择素材"}
      </button>}>
      <div className="material-info">
        <p className="material-info-kicker">{MATERIAL_LABELS[value.category]}<span>{value.source === "local" ? "我的素材" : "预置素材"}</span></p>
        <h3>{group.name}</h3>
        {(modes.length > 1 || angles.length > 1) && <section className="material-info-views" aria-label="素材视角">
          <div className="lightbox-block-label">视角预览</div>
          {modes.length > 1 && <div className="material-segments" role="group" aria-label="预览姿势图类型">
            {modes.map((kind) => <button type="button" key={kind} aria-pressed={mode === kind} onClick={() => changeMode(kind)}>
              {kind === "depth" ? "深度图" : "素体白模"}
            </button>)}
          </div>}
          {angles.length > 1 && <MaterialAngles items={angles} activeId={value.id} onChange={setValue} label="预览视角" />}
        </section>}
        {(group.code || rows.length > 0 || mode) && <dl className="material-info-list">
          {group.code && <div><dt>素材编号</dt><dd><code>{group.code}</code></dd></div>}
          {mode && <div><dt>图型</dt><dd>{mode === "depth" ? "深度图" : "素体白模"}</dd></div>}
          {rows.map(({ label, entries }) => <div key={label}><dt>{label}</dt><dd>{entries.join("、")}</dd></div>)}
        </dl>}
        {value.description && <section className="prompt-block">
          <div className="lightbox-block-label">素材描述</div>
          <p>{value.description}</p>
        </section>}
      </div>
    </ImageViewer>
  );
}
