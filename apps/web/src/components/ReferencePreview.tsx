import { ImageViewer } from "./ImageViewer";

export function ReferencePreview({ items, index, onChange, onClose, backLabel = "返回创作" }: {
  backLabel?: string;
  items: { id: string; url: string; name: string }[];
  index: number; onChange: (index: number) => void; onClose: () => void;
}) {
  const item = items[index];
  if (!item) return null;
  return <ImageViewer image={{ id: item.id, url: item.url, alt: item.name }} title="参考图预览" eyebrow="REFERENCE"
    onClose={onClose} navigation={{ index, total: items.length, canGoPrev: index > 0, canGoNext: index < items.length - 1,
      onPrev: () => onChange(index - 1), onNext: () => onChange(index + 1) }}
    actions={<button className="button button-secondary" type="button" onClick={onClose}>{backLabel}</button>}>
    <p className="reference-caption">图 {index + 1} · {item.name}</p>
  </ImageViewer>;
}
