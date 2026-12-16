import { useEffect, useRef, useState, type FormEvent } from "react";
import { Loader2, Plus, Trash2 } from "lucide-react";
import { DEFAULT_CREATIVE_SETTINGS, MAX_CREATIVE_ITEMS, STYLE_LIMIT, TEMPLATE_LIMIT } from "../../shared/gallery";
import type { CreativeSettings } from "../../shared/types";
import { fetchCreativeSettings, saveCreativeSettings } from "../api";
import { errorMessage, isAbortError } from "../lib/format";
import { createLocalId } from "../lib/storage";

export type CreativeSection = "templates" | "styles";
export interface EditorStatus { dirty: boolean; busy: boolean }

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
          <p>占位符就是模板里的填空。点「下一步」后，Iris 会把它换成你选的素材或画风的信息。</p>
          <dl className="creative-placeholder-demo">
            <div><dt>模板里写</dt><dd><code>{"姿势：按照${pose.image}摆姿势（${pose.instruction}）。"}</code></dd></div>
            <div><dt>创作台里看到</dt><dd>姿势：按照图2摆姿势（前倾・手扶膝 · 正面）。</dd></div>
          </dl>
          <p><strong>常用占位符</strong>（以下是示例，实际值随选择变化）</p>
          <dl className="creative-placeholder-list">
            <div><dt><code>{"${person.image}"}</code></dt><dd>人物参考图的序号，例如「图1」。</dd></div>
            <div><dt><code>{"${person.instruction}"}</code></dt><dd>人物的简短特征，例如「短发」。</dd></div>
            <div><dt><code>{"${pose.instruction}"}</code></dt><dd>姿势简述，例如「前倾・手扶膝 · 正面」。</dd></div>
            <div><dt><code>{"${pose.description}"}</code></dt><dd>素材描述，例如「全身单人・标准系 · 站姿 · 正面」。</dd></div>
            <div><dt><code>{"${costume.instruction}"}</code></dt><dd>服饰简述，例如「参考名称：米白色针织套装」。</dd></div>
            <div><dt><code>{"${style.instruction}"}</code></dt><dd>画风描述，不带结尾标点，例如「自然柔光，真实肌肤纹理」。</dd></div>
          </dl>
          <p>人物、姿势、服饰都可以取名称（<code>.name</code>）、描述（<code>.description</code>）、图号（<code>.image</code>）和简述（<code>.instruction</code>）。自传素材的简述优先用描述，没写描述就用名称。画风还可以用 <code>{"${style.name}"}</code> 取预设名称，或用 <code>{"${style.description}"}</code> 保留描述原文。</p>
          <p>图号按人物 → 姿势 → 服饰排列，只给已选素材编号。没选的字段会留空，手写的文字不会删除。如果模板没引用画风，所选画风会自动附在末尾。</p>
          <p>只选姿势和服饰时，可用 <code>{"${recipe.faceless}"}</code> 补上无脸穿搭展示说明；其他情况下它留空。</p>
          <details className="creative-default-example">
            <summary>查看完整默认模板</summary>
            <p>默认按三类素材都选齐编写。少选时，请在创作台调整参考图数量和对应句子。</p>
            <pre className="creative-template-example">{DEFAULT_CREATIVE_SETTINGS.templates[0].body}</pre>
          </details>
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
