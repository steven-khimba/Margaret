import {
  BookOpen,
  CalendarDays,
  Check,
  ClipboardList,
  Menu,
  Settings,
} from "lucide-react";
interface SidebarProps {
  open: boolean;
  businessName: string;
  role: string;
  view: string;
  pendingCount: number;
  onNavigate: (view: string) => void;
  onToggle: () => void;
}
const navigation = [
  ["Today", ClipboardList],
  ["Jobs", CalendarDays],
  ["Approvals", Check],
  ["Memory", BookOpen],
  ["Settings", Settings],
] as const;
export function Sidebar({
  open,
  businessName,
  role,
  view,
  pendingCount,
  onNavigate,
  onToggle,
}: SidebarProps) {
  return (
    <>
      <aside id="workspace-navigation" className={open ? "open" : ""}>
        <a className="brand" href="/" aria-label="Margaret home">
          <svg width="34" height="34" viewBox="0 0 34 34" fill="none">
            <path
              d="M3 26V8l7 12 7-12v18M17 26V8l7 12 7-12v18"
              stroke="currentColor"
              strokeWidth="2.5"
              strokeLinejoin="round"
            />
          </svg>
          Margaret<span className="brand-dot">.</span>
        </a>
        <div className="workspace">{businessName}</div>
        <nav aria-label="Main navigation">
          {navigation.map(([name, Icon]) => (
            <button
              key={name}
              className={view === name ? "active" : ""}
              aria-current={view === name ? "page" : undefined}
              onClick={() => onNavigate(name)}
            >
              <Icon size={20} aria-hidden="true" />
              <span className="nav-label">{name}</span>
              {name === "Approvals" && pendingCount > 0 && (
                <span className="count">{pendingCount}</span>
              )}
            </button>
          ))}
        </nav>
        <div className="aside-foot">
          <div className="account">
            <span className="avatar">Y</span>
            <span>{role}</span>
          </div>
        </div>
      </aside>
      <div className="mobile-bar">
        <button
          onClick={onToggle}
          aria-label="Toggle navigation"
          aria-expanded={open}
          aria-controls="workspace-navigation"
        >
          <Menu size={20} />
        </button>
        <strong>Margaret.</strong>
      </div>
    </>
  );
}
