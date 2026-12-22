import { useState } from "react";
import { ArrowLeft, ArrowRight } from "lucide-react";
import { GALLERY_PAGE_SIZES } from "../../shared/gallery";

export function GalleryPages({ total, offset, size, onPage, onSize }: {
  total: number; offset: number; size: number; onPage: (offset: number) => void; onSize: (size: number) => void;
}) {
  const [target, setTarget] = useState("");
  const page = 1 + Math.floor(offset / size);
  const pages = Math.ceil(total / size);
  const start = Math.max(1, Math.min(page - 2, pages - 4));
  return <nav className="material-pages" aria-label="素材分页">
    {pages > 1 && <>
      <div className="material-segments">
        <button type="button" aria-label="上一页" disabled={page === 1} onClick={() => onPage(offset - size)}><ArrowLeft size={15} /></button>
        {Array.from({ length: Math.min(pages, 5) }, (_, i) => start + i).map((n) => (
          <button key={n} type="button" aria-current={n === page ? "page" : undefined} onClick={() => onPage((n - 1) * size)}>{n}</button>
        ))}
        <button type="button" aria-label="下一页" disabled={page === pages} onClick={() => onPage(offset + size)}><ArrowRight size={15} /></button>
      </div>
      <form onSubmit={(event) => { event.preventDefault(); onPage((Number(target) - 1) * size); }}>
        <input aria-label="跳转页码" type="number" required min={1} max={pages} placeholder={String(page)} value={target} onChange={(event) => setTarget(event.target.value)} />
        <span>/ {pages} 页</span><button type="submit">跳转</button>
      </form>
    </>}
    <select aria-label="每页素材数量" value={size} onChange={(event) => onSize(Number(event.target.value))}>
      {GALLERY_PAGE_SIZES.map((n) => <option value={n} key={n}>{n} 项 / 页</option>)}
    </select>
  </nav>;
}
