import { useEffect, useRef, useState, type FormEvent } from "react";
import { Check, ChevronDown, CodeXml, Loader2, Plus, Trash2 } from "lucide-react";
import { TemplateInput } from "./TemplateInput";
import { invalidPlaceholder, DEFAULT_CREATIVE_SETTINGS, MAX_CREATIVE_ITEMS, STYLE_LIMIT, TEMPLATE_LIMIT } from "../../shared/gallery";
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
  const nameRef = useRef<HTMLInputElement>(null);
  const saveLock = useRef(false);
  const templates = section === "templates";
  const label = templates ? "模板" : "画风预设";
  const items = draft?.[section] ?? [];
  const selected = items.find(({ id }) => id === selectedId);
  const content = selected ? ("body" in selected ? selected.body : selected.description) : "";
  const limit = templates ? TEMPLATE_LIMIT : STYLE_LIMIT;
  const invalid = templates && draft?.templates.find((item) => !item.body.trim() || invalidPlaceholder(item.body));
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
    window.requestAnimationFrame(() => { nameRef.current?.focus(); nameRef.current?.select(); });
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
    if (!draft || saveLock.current || invalid || !dirty) return;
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
      <div className="creative-editor-scroll">
        <div className="creative-collection">
          <div className="creative-collection-heading">
            <h3>{templates ? "我的模板" : "我的画风"}<small>{items.length} / {MAX_CREATIVE_ITEMS}</small></h3>
            <button type="button" className="button button-secondary" onClick={add} disabled={busy || items.length >= MAX_CREATIVE_ITEMS}>
              <Plus size={15} />新建{label}
            </button>
          </div>
          <div className="creative-item-picker" role="group" aria-label={label}>
            {items.map((item) => (
              <button type="button" key={item.id} disabled={busy} aria-pressed={item.id === selectedId}
                onClick={() => setSelectedId(item.id)} title={item.name}>
                <span>{item.name.trim() || "未命名"}</span>
                {templates && draft.activeTemplateId === item.id && <small>{saved?.activeTemplateId === item.id ? "当前" : "保存后启用"}</small>}
              </button>
            ))}
          </div>
          {!items.length && <p>暂无画风预设。新建画风后，就可以在素材图库中选用了。</p>}
        </div>
        {selected && <div className="creative-fields">
          <label className="provider-field">
            <span className="provider-field-label">{templates ? "模板名称" : "画风名称"}</span>
            <input className="provider-input" ref={nameRef} value={selected.name} onChange={(event) => updateName(event.target.value)} required maxLength={60} disabled={busy} />
          </label>
          {templates ? <TemplateInput key={selected.id} disabled={busy} value={content} onChange={updateContent} /> : <label className="provider-field">
            <span className="provider-field-label">画风描述
              <small aria-hidden="true">{content.length} / {limit}</small>
            </span>
            <textarea className="provider-input" key={selected.id} value={content} onChange={(event) => updateContent(event.target.value)}
              placeholder="描述光线、色调、质感等，例如：自然柔光，低饱和暖色，细腻胶片颗粒。"
              required maxLength={limit} rows={6} disabled={busy} />
          </label>}
          {templates ? <TemplateHelp /> : <p>在素材图库底部选用画风，点击「下一步」后，画风描述会填入创作草稿。</p>}
        </div>}
      </div>
      {invalid && (invalid.id !== selectedId || !content.trim()) && <p role="alert" className="material-error creative-save-error">请检查「{invalid.name}」的模板内容和占位符。</p>}
      {error && <p className="material-error creative-save-error" role="alert">{error}</p>}
      <div className="provider-form-footer">
        {selected && <button type="button" className="provider-delete-button" disabled={busy || (templates && items.length <= 1)} onClick={remove}>
          <Trash2 size={14} />移除{label}
        </button>}
        <div className="provider-save-area">
          {dirty && <span className="creative-dirty">尚未保存</span>}
          {templates && selected && draft.activeTemplateId !== selected.id && (
            <button type="button" className="button button-secondary" disabled={busy}
              onClick={() => setDraft({ ...draft, activeTemplateId: selected.id })}>
              <Check size={14} />设为当前模板
            </button>
          )}
          <button type="submit" className="button button-primary" disabled={!dirty || busy || Boolean(invalid)}>{busy ? "正在保存…" : "保存更改"}</button>
        </div>
      </div>
    </form>
  );
}

function TemplateHelp() {
  return (
    <details className="creative-field-help">
      <summary><CodeXml size={16} />可用占位符<ChevronDown size={15} /></summary>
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
    </details>
  );
}
