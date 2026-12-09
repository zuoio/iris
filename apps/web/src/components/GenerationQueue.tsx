import { useEffect, useId, useRef, useState } from "react";
import { Clock3, ListTodo, Loader2 } from "lucide-react";
import type { ActiveGeneration } from "../../shared/types";

export function GenerationQueue({ jobs, onSelectSession }: {
  jobs: ActiveGeneration[];
  onSelectSession: (id: string) => void;
}) {
  const [open, setOpen] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const panelId = useId();
  const running = jobs.filter((job) => job.status === "generating").length;
  const queued = jobs.length - running;

  useEffect(() => {
    if (!open) return;
    const outside = (event: PointerEvent) => {
      if (event.target instanceof Node && !rootRef.current?.contains(event.target)) setOpen(false);
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      if (rootRef.current?.contains(document.activeElement)) buttonRef.current?.focus();
      setOpen(false);
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("keydown", escape);
    };
  }, [open]);

  return (
    <div ref={rootRef} className="generation-queue"
      onPointerEnter={(event) => { if (event.pointerType === "mouse") setOpen(true); }}
      onPointerLeave={(event) => { if (event.pointerType === "mouse") setOpen(false); }}
      onBlur={(event) => { if (!event.currentTarget.contains(event.relatedTarget)) setOpen(false); }}>
      <button ref={buttonRef} type="button" className={`icon-button queue-trigger${jobs.length ? " is-active" : ""}`}
        aria-label={`生图任务：${running} 生成中，${queued} 排队中`} aria-expanded={open} aria-controls={panelId}
        onClick={() => setOpen((current) => !current)}>
        <ListTodo size={19} aria-hidden="true" />
        {!!jobs.length && <span className="queue-badge" aria-hidden="true">{jobs.length > 99 ? "99+" : jobs.length}</span>}
      </button>
      <section id={panelId} className="queue-panel" aria-label="生图任务列表" hidden={!open}>
        <div className="queue-heading"><strong>生图任务</strong><span>{running} 生成中 · {queued} 排队中</span></div>
        {jobs.length === 0 ? <p className="queue-empty">当前没有排队或生成中的任务。</p> : (
          <ul className="queue-jobs">
            {jobs.map((job) => {
              const sessionId = job.sessionId;
              const status = job.status === "generating" ? "生成中" : "排队中";
              const contents = <>
                {job.status === "generating" ? <Loader2 size={15} className="spin" aria-hidden="true" /> : <Clock3 size={15} aria-hidden="true" />}
                <span className="queue-job-copy"><strong>{job.prompt}</strong><small>{job.title} · {job.providerName}</small></span>
                <span className={`queue-job-status is-${job.status}`}>{status}</span>
              </>;
              return <li key={job.id}>
                {sessionId ? <button type="button" className="queue-job" onClick={() => {
                  buttonRef.current?.focus();
                  setOpen(false);
                  onSelectSession(sessionId);
                }}>{contents}</button> : <div className="queue-job">{contents}</div>}
              </li>;
            })}
          </ul>
        )}
      </section>
    </div>
  );
}
