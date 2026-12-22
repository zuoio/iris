import type { ActiveGeneration } from "../../shared/types";
import { GenerationQueue } from "./GenerationQueue";
import { Images, Menu, Plus, Settings2 } from "lucide-react";
import type { View } from "../types";

interface TopbarProps {
  view: View;
  title: string;
  activeJobs: ActiveGeneration[];
  onSelectSession: (id: string) => void;
  imageCount: number;
  onOpenSidebar: () => void;
  onOpenLibrary: () => void;
  onNewSession: () => void;
  onOpenProviders: () => void;
}

export function Topbar({
  view,
  title,
  activeJobs,
  onSelectSession,
  imageCount,
  onOpenSidebar,
  onOpenLibrary,
  onNewSession,
  onOpenProviders,
}: TopbarProps) {
  return (
    <header className="topbar">
      <div className="topbar-leading">
        <button
          type="button"
          className="icon-button menu-toggle"
          onClick={onOpenSidebar}
          aria-label="打开导航"
        >
          <Menu size={19} />
        </button>
        <div className="topbar-heading">
          <span className="topbar-eyebrow">{view === "create" ? "创作台" : view === "gallery" ? "素材图库" : "作品库"}</span>
          <span className="topbar-title">{view === "create" ? title : view === "gallery" ? "选择参考素材" : "全部作品"}</span>
        </div>
      </div>

      <div className="topbar-actions">
        <GenerationQueue jobs={activeJobs} onSelectSession={onSelectSession} />
        {view === "create" ? (
          <button
            type="button"
            className="topbar-action"
            onClick={onOpenLibrary}
            aria-label="打开作品库"
          >
            <Images size={16} strokeWidth={1.8} />
            <span>作品库</span>
            {imageCount > 0 && <span className="topbar-count">{imageCount}</span>}
          </button>
        ) : (
          <button
            type="button"
            className="topbar-action"
            onClick={onNewSession}
            aria-label="新建创作"
          >
            <Plus size={16} strokeWidth={2} />
            <span>新建创作</span>
          </button>
        )}
        <button
          type="button"
          className="icon-button topbar-help"
          onClick={onOpenProviders}
          aria-label="设置"
          title="设置"
        >
          <Settings2 size={18} strokeWidth={1.8} />
        </button>
      </div>
    </header>
  );
}
