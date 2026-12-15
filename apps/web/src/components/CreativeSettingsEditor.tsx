import { useEffect, useRef, useState, type FormEvent } from "react";
import { Loader2, Plus, Trash2 } from "lucide-react";
import { DEFAULT_CREATIVE_SETTINGS, MAX_CREATIVE_ITEMS, STYLE_LIMIT, TEMPLATE_LIMIT } from "../../shared/gallery";
import type { CreativeSettings } from "../../shared/types";
import { fetchCreativeSettings, saveCreativeSettings } from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import { createLocalId } from "../lib/storage";

export type CreativeSection = "templates" | "styles";
export interface EditorStatus { dirty: boolean; busy: boolean }

const INLINE_TEMPLATE_EXAMPLE = `请根据提供的 3 张参考图，生成一张完整的真实人物照片：
• 人物：\${person.image}中的人物，保持其脸型、五官、发型和发色一致。所有裸露皮肤与脸部肤色统一。
• 服装：让人物穿上\${costume.image}中展示的整套服装和配饰（$costume.instruction），颜色、款式、面料与配饰均以参考图为准。
• 姿势：按照\${pose.image}中的动作和镜头角度摆姿势（\${pose.instruction}）；姿势图只是动作示意，最终画面中的人物是真人。
• 风格：\${style.instruction}。人物比例协调，手部与五官自然，光影统一。
画面中没有任何文字、标志或水印。`;

export function CreativeSettingsEditor({ section, onStatus, onSaved }: {
  section: CreativeSection;
  onStatus: (status: EditorStatus) => void;
  onSaved: () => void;
}) {
  const [saved, setSaved] = useState<CreativeSettings | null>(null);
  const [draft, setDraft] = useState<CreativeSettings | null>(null);
  const [selectedId, setSelectedId] = useState("");
  const [reload, setReload] = useState(0);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const saveLock = useRef(false);
  const templates = section === "templates";
  const label = templates ? "模板" : "画风预设";
  const items = draft?.[section] ?? [];
  const selected = items.find(({ id }) => id === selectedId);
  const dirty = Boolean(draft && saved && JSON.stringify(draft) !== JSON.stringify(saved));

  useEffect(() => {
    onStatus({ dirty, busy });
  }, [dirty, busy, onStatus]);

  useEffect(() => {
    const controller = new AbortController();
    setError("");
    void fetchCreativeSettings(controller.signal).then((settings) => {
      setSaved(settings); setDraft(settings);
      setSelectedId(templates ? settings.activeTemplateId : settings.styles[0]?.id ?? "");
    }).catch((reason: unknown) => { if (!isAbortError(reason)) setError(errorMessage(reason)); });
    return () => controller.abort();
  }, [templates, reload]);

  const updateName = (name: string) => {
    setDraft((current) => current && (templates
      ? { ...current, templates: current.templates.map((item) => item.id === selectedId ? { ...item, name } : item) }
      : { ...current, styles: current.styles.map((item) => item.id === selectedId ? { ...item, name } : item) }));
  };
  const updateContent = (content: string) => {
    setDraft((current) => current && (templates
      ? { ...current, templates: current.templates.map((item) => item.id === selectedId ? { ...item, body: content } : item) }
      : { ...current, styles: current.styles.map((item) => item.id === selectedId ? { ...item, description: content } : item) }));
  };
  const add = () => {
    if (!draft || items.length >= MAX_CREATIVE_ITEMS) return;
    const id = createLocalId();
    setDraft(templates
      ? { ...draft, templates: [...draft.templates, { id, name: "新模板", body: DEFAULT_CREATIVE_SETTINGS.templates[0].body }] }
      : { ...draft, styles: [...draft.styles, { id, name: "新画风", description: "" }] });
    setSelectedId(id);
  };
  const remove = () => {
    if (!draft || !selected || (templates && items.length <= 1)) return;
    if (templates) {
      const remaining = draft.templates.filter(({ id }) => id !== selectedId);
      const activeTemplateId = draft.activeTemplateId === selectedId ? remaining[0].id : draft.activeTemplateId;
      setDraft({ ...draft, templates: remaining, activeTemplateId });
      setSelectedId(activeTemplateId);
    } else {
      const remaining = draft.styles.filter(({ id }) => id !== selectedId);
      setDraft({ ...draft, styles: remaining });
      setSelectedId(remaining[0]?.id ?? "");
    }
  };
  const save = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!draft || saveLock.current || !dirty) return;
    saveLock.current = true;
    setBusy(true);
    setError("");
    try {
      const result = await saveCreativeSettings(draft);
      setSaved(result); setDraft(result);
      onSaved();
    } catch (reason) { setError(errorMessage(reason)); }
    finally { saveLock.current = false; setBusy(false); }
  };

  if (!draft) return <div className="creative-settings-panel material-empty">
    {error ? <><p role="alert">{error}</p><button type="button" className="button button-secondary" onClick={() => setReload((value) => value + 1)}>重试</button></>
      : <p role="status"><Loader2 className="spin" size={16} /> 正在加载设置…</p>}
  </div>;

  return (
    <form className="creative-settings-panel" onSubmit={(event) => void save(event)}>
      <div className="creative-settings-intro">
        <h3>{templates ? "提示词模板" : "画风预设"}</h3>
        <p>{templates ? "进入创作页时使用当前模板。素材未选择时，对应占位符会留空。" : "画风描述会在下一步填入提示词；不选择预设时，按参考图创作。"}</p>
      </div>
      <div className="creative-item-picker">
        <label>{label}<select value={selectedId} disabled={busy || !items.length} onChange={(event) => setSelectedId(event.target.value)}>
          {!items.length && <option value="">暂未添加</option>}
          {items.map((item) => <option key={item.id} value={item.id}>{item.name || "未命名"}{templates && draft.activeTemplateId === item.id ? "（当前）" : ""}</option>)}
        </select></label>
        <button type="button" className="button button-secondary" onClick={add} disabled={busy || items.length >= MAX_CREATIVE_ITEMS}><Plus size={15} />新建{label}</button>
      </div>
      {selected && <>
        <label>名称<input value={selected.name} onChange={(event) => updateName(event.target.value)} required maxLength={60} disabled={busy} /></label>
        <label>{templates ? "模板内容" : "画风描述"}
          <textarea value={"body" in selected ? selected.body : selected.description} onChange={(event) => updateContent(event.target.value)}
            required maxLength={templates ? TEMPLATE_LIMIT : STYLE_LIMIT} rows={templates ? 6 : 4} disabled={busy} />
        </label>
        {templates && <details className="creative-field-help">
          <summary>可用占位符</summary>
          <p><code>person</code>、<code>pose</code>、<code>costume</code> 可引用 <code>name</code>、<code>description</code> 和 <code>image</code>（如「图2」）。<code>style</code> 可引用 <code>name</code> 和 <code>description</code>。</p>
          <p><code>instruction</code> 是可嵌入句子的简短内容，如 <code>{"（${pose.instruction}）"}</code> 或 <code>{"风格：${style.instruction}。"}</code>。<code>{"${pose.line}"}</code> 则是含图片序号和小标题的完整说明，适合单独占一行。</p>
          <p>占位符也可写成 <code>$costume.instruction</code>。未引用任何画风字段时，选中的画风会附加在末尾。</p>
          <p>示例（适用于人物、姿势、服饰和画风都已选时，可复制到模板中）：</p>
          <pre className="creative-template-example">{INLINE_TEMPLATE_EXAMPLE}</pre>
        </details>}
        <div className="creative-item-actions">
          {templates && (draft.activeTemplateId === selected.id ? <span>正在使用此模板</span>
            : <button type="button" className="button button-secondary" disabled={busy}
              onClick={() => setDraft({ ...draft, activeTemplateId: selected.id })}>设为当前模板</button>)}
          <button type="button" className="button button-secondary" disabled={busy || (templates && items.length <= 1)} onClick={remove}>
            <Trash2 size={14} /> 移除{label}
          </button>
        </div>
      </>}
      {error && <p className="material-error" role="alert">{error}</p>}
      <div className="creative-settings-save">
        <span>{dirty ? "尚未保存" : ""}</span>
        <button type="submit" className="button button-primary" disabled={!dirty || busy}>{busy ? "正在保存…" : "保存更改"}</button>
      </div>
    </form>
  );
}
