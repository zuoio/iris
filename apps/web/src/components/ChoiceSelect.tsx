import { useId, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { Check, ChevronDown } from "lucide-react";

interface ChoiceSelectProps {
  label: string;
  value: string;
  options: { value: string; label: string }[];
  disabled?: boolean;
  onChange: (value: string) => void;
}

export function ChoiceSelect({ label, value, options, disabled, onChange }: ChoiceSelectProps) {
  const id = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLUListElement>(null);
  const [cursor, setCursor] = useState<number | null>(null);
  const selected = options.findIndex((option) => option.value === value);
  const open = cursor !== null && !disabled;
  const active = open ? Math.min(cursor, options.length - 1) : Math.max(selected, 0);

  useLayoutEffect(() => {
    const button = trigger.current;
    const menu = list.current;
    if (!open || !button || !menu) return;
    const position = () => {
      const rect = button.getBoundingClientRect();
      const below = window.innerHeight - rect.bottom;
      const above = below < Math.min(menu.scrollHeight + 16, 300) && rect.top > below;
      menu.style.maxHeight = `${Math.min(288, (above ? rect.top : below) - 16)}px`;
      menu.style.bottom = above ? `${window.innerHeight - rect.top + 5}px` : "auto";
      menu.style.top = above ? "auto" : `${rect.bottom + 5}px`;
      menu.style.width = `${Math.max(174, rect.width)}px`;
      menu.style.left = `${Math.max(8, Math.min(rect.left, window.innerWidth - menu.offsetWidth - 8))}px`;
    };
    position();
    const closeOnScroll = (event: Event) => { if (event.target !== menu) setCursor(null); };
    window.addEventListener("resize", position);
    window.addEventListener("scroll", closeOnScroll, true);
    return () => {
      window.removeEventListener("resize", position);
      window.removeEventListener("scroll", closeOnScroll, true);
    };
  }, [open]);

  useLayoutEffect(() => {
    if (open) list.current?.children[active]?.scrollIntoView({ block: "nearest" });
  }, [active, open]);

  function choose(index: number) {
    setCursor(null);
    if (options[index] && index !== selected) onChange(options[index].value);
  }

  function handleKey(event: KeyboardEvent) {
    switch (event.key) {
      case "ArrowDown": setCursor(open ? Math.min(active + 1, options.length - 1) : active); break;
      case "ArrowUp": setCursor(open ? Math.max(active - 1, 0) : active); break;
      case "Home": setCursor(0); break;
      case "End": setCursor(options.length - 1); break;
      case "Enter": case " ": if (open) choose(active); else setCursor(active); break;
      case "Escape": if (!open) return; setCursor(null); event.stopPropagation(); break;
      default: return;
    }
    event.preventDefault();
  }

  return (
    <div className="choice-select">
      <button type="button" ref={trigger} role="combobox" aria-label={label} aria-expanded={open}
        aria-controls={open ? id : undefined} aria-activedescendant={open ? `${id}-${active}` : undefined}
        disabled={disabled || !options.length} onKeyDown={handleKey} onBlur={() => setCursor(null)}
        onClick={(event) => { event.currentTarget.focus(); setCursor(open ? null : active); }}>
        <span>{options[selected]?.label}</span><ChevronDown size={15} />
      </button>
      {open && <ul ref={list} id={id} role="listbox" aria-label={label} onMouseDown={(event) => event.preventDefault()}>
        {options.map((option, index) => (
          <li key={option.value} id={`${id}-${index}`} role="option" aria-selected={index === selected}
            data-active={index === active} onClick={() => choose(index)}>
            {option.label}{index === selected && <Check size={15} />}
          </li>
        ))}
      </ul>}
    </div>
  );
}
