import {
  Flower2,
  LayoutDashboard,
  CreditCard,
  Users,
  MapPin,
  FileText,
  BarChart2,
  Settings,
  LogOut,
  X,
} from 'lucide-react'

const NAV = [
  { id: 'dashboard', label: 'Dashboard', icon: LayoutDashboard },
  { id: 'vouchers', label: 'Vouchers', icon: CreditCard },
  { id: 'sessions', label: 'Sessions', icon: Users },
  { id: 'zones', label: 'Hotspot Zones', icon: MapPin },
  { id: 'logs', label: 'User Logs', icon: FileText },
  { id: 'reports', label: 'Revenue Reports', icon: BarChart2 },
]

function NavLink({ item, active, onClick }) {
  const Icon = item.icon
  return (
    <button
      onClick={onClick}
      className={`group flex w-full items-center rounded-full px-3.5 py-2.5 text-[13px] font-semibold transition-all duration-150 select-none outline-none border ${
        active
          ? 'border-border-brand-subtle bg-brand-softer text-fg-brand shadow-inset'
          : 'border-transparent bg-transparent text-body hover:bg-neutral-primary-medium hover:text-heading'
      }`}
    >
      <Icon
        className={`mr-3 h-4 w-4 transition-colors ${
          active ? 'text-fg-brand' : 'text-body-subtle group-hover:text-heading'
        }`}
      />
      <span>{item.label}</span>
    </button>
  )
}

export default function Sidebar({ view, onNavigate, onLogout, open, onClose }) {
  return (
    <>
      {/* Mobile backdrop */}
      {open && (
        <div
          className="fixed inset-0 z-30 bg-black/50 backdrop-blur-sm lg:hidden"
          onClick={onClose}
        />
      )}

      <aside
        className={`fixed inset-y-0 left-0 z-40 flex w-64 flex-col border-r border-border-default bg-neutral-primary px-4 py-5 transition-transform duration-300 lg:static lg:z-10 lg:translate-x-0 ${
          open ? 'translate-x-0' : '-translate-x-full'
        }`}
      >
        <div className="mb-8 flex items-center justify-between px-1">
          <div className="flex items-center gap-3">
            <div className="flex h-9 w-9 items-center justify-center rounded-[11px] bg-brand text-white shadow-[inset_0_1px_0_rgba(255,255,255,0.28)]">
              <Flower2 className="h-4.5 w-4.5" />
            </div>
            <h1 className="text-[17px] font-bold tracking-tight text-heading">
              Rose<span className="text-fg-brand">Net</span>
            </h1>
          </div>
          <button
            onClick={onClose}
            className="flex h-8 w-8 items-center justify-center rounded-full border border-border-default bg-neutral-primary-medium text-body hover:text-heading lg:hidden"
            aria-label="Close menu"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <nav className="flex-1 space-y-1.5 overflow-y-auto px-0.5">
          {NAV.map((item) => (
            <NavLink
              key={item.id}
              item={item}
              active={view === item.id}
              onClick={() => onNavigate(item.id)}
            />
          ))}
        </nav>

        <div className="mt-4 border-t border-border-default pt-5 px-1">
          <div className="mb-5 rounded-[18px] border border-border-default bg-neutral-secondary-soft p-3.5 text-left">
            <h4 className="mb-1.5 font-mono text-[10px] font-medium uppercase tracking-[0.12em] text-body-subtle">
              System Status
            </h4>
            <div className="flex items-center gap-2 text-[13px] font-semibold text-fg-success">
              <span className="h-2 w-2 rounded-full bg-success" />
              Console Active
            </div>
          </div>

          <div className="flex items-center justify-between px-1">
            <button
              onClick={() => onNavigate('settings')}
              className={`flex h-9 w-9 items-center justify-center rounded-full border transition-all duration-150 ${
                view === 'settings'
                  ? 'border-border-brand-subtle bg-brand-softer text-fg-brand'
                  : 'border-border-default bg-neutral-primary-medium text-body hover:border-border-default-strong hover:text-heading'
              }`}
              aria-label="Settings"
            >
              <Settings className="h-4 w-4" />
            </button>
            <button
              onClick={onLogout}
              className="flex h-9 w-9 items-center justify-center rounded-full border border-border-default bg-neutral-primary-medium text-body transition-all duration-150 hover:border-border-danger hover:bg-danger-soft hover:text-fg-danger"
              aria-label="Log out"
            >
              <LogOut className="h-4 w-4" />
            </button>
          </div>
        </div>
      </aside>
    </>
  )
}
