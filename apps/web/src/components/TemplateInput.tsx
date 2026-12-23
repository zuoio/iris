import { useLayoutEffect, useRef, type ReactNode } from "react";
import { invalidPlaceholder, placeholders, TEMPLATE_FIELDS, TEMPLATE_LIMIT } from "../../shared/gallery";

const groups = { person: "人物", pose: "姿势", costume: "服饰", style: "画风", recipe: "组合" };
const labels = { image: "图号", name: "名称", description: "描述", instruction: "简述", faceless: "无脸穿搭说明" };

function highlight(value: string) {
  const parts: ReactNode[] = [];
  let offset = 0;
  for (const match of value.matchAll(placeholders())) {
    parts.push(value.slice(offset, match.index), <mark key={match.index} className={invalidPlaceholder(match[0]) ? "invalid" : ""}>{match[0]}</mark>);
    offset = match.index + match[0].length;
  }
  parts.push(value.slice(offset), "\n");
  return parts;
}

export function TemplateInput({ value, disabled, onChange }: {
  value: string; disabled: boolean; onChange: (value: string) => void;
}) {
  const input = useRef<HTMLTextAreaElement>(null);
  const mirror = useRef<HTMLDivElement>(null);
  const invalid = invalidPlaceholder(value);
  const sync = () => {
    if (mirror.current && input.current) mirror.current.scrollTop = input.current.scrollTop;
  };
  useLayoutEffect(sync, [value]);
  const insert = (token: string) => {
    const el = input.current;
    if (!el || !token) return;
    const { selectionStart: start, selectionEnd: end } = el;
    const next = value.slice(0, start) + token + value.slice(end);
    if (next.length > TEMPLATE_LIMIT) {
      el.setCustomValidity("插入后将超出模板长度限制，请先精简内容。");
      el.reportValidity();
      el.setCustomValidity("");
      return;
    }
    el.setRangeText(token, start, end, "end");
    onChange(next);
    el.focus();
  };
  return <div className="provider-field">
    <div className="provider-field-label"><label htmlFor="template-body">模板内容</label>
      <small>{value.length} / {TEMPLATE_LIMIT}</small>
      <select aria-label="插入占位符" value="" disabled={disabled} onChange={(event) => insert(event.target.value)}>
        <option value="" disabled>插入占位符</option>
        {Object.entries(TEMPLATE_FIELDS).map(([owner, fields]) => <optgroup key={owner} label={groups[owner as keyof typeof groups]}>
          {fields.map((key) => {
            const token = "${" + owner + "." + key + "}";
            return <option key={key} value={token}>{labels[key]} · {token}</option>;
          })}
        </optgroup>)}
      </select>
    </div>
    <div className="template-input">
      <div aria-hidden="true" ref={mirror} className="provider-input template-mirror">{highlight(value)}</div>
      <textarea id="template-body" ref={input} className="provider-input" rows={9} required disabled={disabled}
        value={value} onChange={(event) => onChange(event.target.value)} onScroll={sync} aria-invalid={invalid}
        spellCheck={false} placeholder="输入提示词，可在光标处插入占位符" maxLength={TEMPLATE_LIMIT} />
    </div>
    {invalid && <span className="material-error" role="alert">占位符无效或未闭合，请用「插入占位符」选择支持的字段。</span>}
  </div>;
}
