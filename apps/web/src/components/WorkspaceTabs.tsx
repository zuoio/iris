import type { KeyboardEvent } from "react";
import type { LucideIcon } from "lucide-react";

export function WorkspaceTabs<T extends string>({ id, label, choices, active, onSelect, vertical = false }: {
  id: string;
  label: string;
  vertical?: boolean;
  choices: ReadonlyArray<{ id: T; label: string; icon?: LucideIcon }>;
  active: T;
  onSelect: (id: T) => void;
}) {
  function moveFocus(event: KeyboardEvent<HTMLButtonElement>, index: number) {
    const last = choices.length - 1;
    const next = event.key === (vertical ? "ArrowDown" : "ArrowRight") ? (index + 1) % choices.length
      : event.key === (vertical ? "ArrowUp" : "ArrowLeft") ? (index + last) % choices.length
      : event.key === "Home" ? 0 : event.key === "End" ? last : -1;
    if (next < 0) return;
    event.preventDefault();
    event.currentTarget.parentElement?.querySelectorAll<HTMLButtonElement>("[role=tab]")[next]?.focus();
  }
  return (
    <div className="workspace-tabs" role="tablist" aria-orientation={vertical ? "vertical" : "horizontal"} aria-label={label}>
      {choices.map((choice, index) => (
        <button key={choice.id} id={`${id}-${choice.id}`} type="button" role="tab" aria-selected={active === choice.id}
          aria-controls={`${id}-panel`} tabIndex={active === choice.id ? 0 : -1}
          onKeyDown={(event) => moveFocus(event, index)} onClick={() => onSelect(choice.id)}>
          {choice.icon && <choice.icon size={17} aria-hidden="true" />}{choice.label}
        </button>
      ))}
    </div>
  );
}
