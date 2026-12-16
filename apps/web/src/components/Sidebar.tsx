import { useRef, useState, type KeyboardEvent } from "react";
import { Images, LayoutGrid, Pencil, PenLine, Plus, Settings2, Trash2, X } from "lucide-react";
import type { ChatSession } from "../types";
import type { View } from "../types";
import { formatRelativeTime } from "../lib/format";
import { BrandMark } from "./BrandMark";

interface SidebarProps {
  view: View;
  sessions: ChatSession[];
  activeSessionId: string;
  imageCount: number;
  apiConfigured: boolean;
  mobileOpen: boolean;
  onCloseMobile: () => void;
  onNewSession: () => void;
  onSelectSession: (id: string) => void;
  onRenameSession: (id: string, title: string) => void;
  onDeleteSession: (id: string) => void;
  onNavigate: (view: View) => void;
  onOpenProviders: () => void;
}

export function Sidebar({
  view,
  sessions,
  activeSessionId,
  imageCount,
  apiConfigured,
  mobileOpen,
  onCloseMobile,
  onNewSession,
  onSelectSession,
  onRenameSession,
  onDeleteSession,
  onNavigate,
  onOpenProviders,
}: SidebarProps) {
  const visibleSessions = sessions.filter((session) => session.messages.length > 0);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [draftTitle, setDraftTitle] = useState("");
  // Guards the blur that may follow Enter/Escape before the input unmounts.
  const editClosedRef = useRef(false);

  const beginEditing = (session: ChatSession) => {
    editClosedRef.current = false;
    setDraftTitle(session.title);
    setEditingId(session.id);
  };

  const closeEditing = () => {
    editClosedRef.current = true;
    setEditingId(null);
  };

  const commitEditing = (session: ChatSession) => {
    const title = draftTitle.trim();
    closeEditing();
    if (title && title !== session.title) onRenameSession(session.id, title);
  };

  const handleEditBlur = (session: ChatSession) => {
    if (editClosedRef.current) {
      editClosedRef.current = false;
      return;
    }
    commitEditing(session);
  };

  const handleEditKeyDown = (
    event: KeyboardEvent<HTMLInputElement>,
    session: ChatSession,
  ) => {
    if (event.key === "Enter") {
      event.preventDefault();
      event.stopPropagation();
      commitEditing(session);
    } else if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      closeEditing();
    }
  };

  return (
    <>
      <button
        type="button"
        className={`sidebar-scrim ${mobileOpen ? "is-visible" : ""}`}
        aria-label="关闭导航"
        tabIndex={mobileOpen ? 0 : -1}
        onClick={onCloseMobile}
      />
      <aside className={`sidebar ${mobileOpen ? "is-open" : ""}`} aria-label="主导航">
        <div className="sidebar-top">
          <button
            className="brand"
            type="button"
            onClick={() => {
              onNavigate("create");
              onCloseMobile();
            }}
            aria-label="Iris 首页"
          >
            <BrandMark size={38} />
            <span className="brand-type">
              <span className="brand-name">iris</span>
              <span className="brand-sub">图像工作室</span>
            </span>
          </button>
          <button
            type="button"
            className="icon-button sidebar-close"
            onClick={onCloseMobile}
            aria-label="关闭导航"
          >
            <X size={18} />
          </button>
        </div>

        <button
          type="button"
          className="new-session-button"
          onClick={() => {
            onNewSession();
            onCloseMobile();
          }}
        >
          <span className="new-session-icon">
            <Plus size={16} strokeWidth={2.2} />
          </span>
          <span>新建创作</span>
        </button>

        <nav className="primary-nav" aria-label="工作区">
          <button
            type="button"
            className={`nav-item ${view === "create" ? "is-active" : ""}`}
            onClick={() => {
              onNavigate("create");
              onCloseMobile();
            }}
          >
            <PenLine size={17} strokeWidth={1.8} />
            <span>创作台</span>
          </button>
          <button
            type="button"
            className={`nav-item ${view === "library" ? "is-active" : ""}`}
            onClick={() => {
              onNavigate("library");
              onCloseMobile();
            }}
          >
            <LayoutGrid size={17} strokeWidth={1.8} />
            <span>作品库</span>
            {imageCount > 0 && <span className="nav-count">{imageCount > 999 ? "999+" : imageCount}</span>}
          </button>
          <button type="button" className={`nav-item ${view === "gallery" ? "is-active" : ""}`} aria-current={view === "gallery" ? "page" : undefined}
            onClick={() => { onNavigate("gallery"); onCloseMobile(); }}>
            <Images size={17} strokeWidth={1.8} /><span>素材图库</span>
          </button>
        </nav>

        <div className="session-section">
          <div className="session-heading">
            <span>最近创作</span>
            <span className="session-heading-line" />
          </div>

          <div className="session-list">
            {visibleSessions.length === 0 ? (
              <p className="session-empty">你的创作会出现在这里。</p>
            ) : (
              visibleSessions.map((session) => {
                const isEditing = editingId === session.id;
                return (
                  <div
                    key={session.id}
                    className={`session-row ${session.id === activeSessionId && view === "create" ? "is-active" : ""} ${isEditing ? "is-editing" : ""}`}
                  >
                    {isEditing ? (
                      <div className="session-edit">
                        <span className="session-dot" aria-hidden="true" />
                        <span className="session-copy">
                          <input
                            type="text"
                            className="session-edit-input"
                            value={draftTitle}
                            maxLength={60}
                            autoFocus
                            aria-label="创作标题"
                            onChange={(event) => setDraftTitle(event.target.value)}
                            onFocus={(event) => event.currentTarget.select()}
                            onBlur={() => handleEditBlur(session)}
                            onKeyDown={(event) => handleEditKeyDown(event, session)}
                          />
                          <span className="session-time">{formatRelativeTime(session.updatedAt)}</span>
                        </span>
                      </div>
                    ) : (
                      <>
                        <button
                          type="button"
                          className="session-button"
                          onClick={() => {
                            onSelectSession(session.id);
                            onCloseMobile();
                          }}
                          title={session.title}
                        >
                          <span className="session-dot" />
                          <span className="session-copy">
                            <span className="session-title">{session.title}</span>
                            <span className="session-time">{formatRelativeTime(session.updatedAt)}</span>
                          </span>
                        </button>
                        <div className="session-actions">
                          <button
                            type="button"
                            className="session-rename"
                            onClick={() => beginEditing(session)}
                            aria-label={`重命名创作：${session.title}`}
                            title="重命名"
                          >
                            <Pencil size={14} />
                          </button>
                          <button
                            type="button"
                            className="session-delete"
                            onClick={() => onDeleteSession(session.id)}
                            aria-label={`删除对话：${session.title}`}
                            title="删除对话"
                          >
                            <Trash2 size={14} />
                          </button>
                        </div>
                      </>
                    )}
                  </div>
                );
              })
            )}
          </div>
        </div>

        <div className="sidebar-foot">
          <button
            type="button"
            className="api-status"
            onClick={() => {
              onOpenProviders();
              onCloseMobile();
            }}
            title="设置"
            aria-label="打开设置"
          >
            <span className={`status-dot ${apiConfigured ? "is-online" : "is-offline"}`} />
            <span className="api-status-copy">
              <span>设置</span>
              <small>
                {apiConfigured ? "外观、供应商、模板和画风" : "模型服务尚未配置"}
              </small>
            </span>
            <Settings2 size={15} strokeWidth={1.8} />
          </button>
          <p className="sidebar-local">LOCAL WORKSPACE · V1.0</p>
        </div>
      </aside>
    </>
  );
}
