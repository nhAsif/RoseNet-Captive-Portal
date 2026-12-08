import { Menu, Search, Bell, Sun, Moon } from 'lucide-react'

export default function Topbar({ onMenu, search, onSearch, theme, onToggleTheme }) {
  return (
    <header className="sticky top-0 z-20 mb-6 flex items-center gap-3 rounded-full border border-border-default bg-neutral-primary/90 px-4 py-2.5 backdrop-blur-md shadow-sm sm:gap-4 sm:px-5">
      <button
        onClick={onMenu}
        className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full border border-border-default bg-neutral-secondary-soft text-body hover:text-heading lg:hidden"
        aria-label="Open menu"
      >
        <Menu className="h-4 w-4" />
      </button>

      <div className="relative flex-1 sm:max-w-xs">
        <Search className="pointer-events-none absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-body-subtle" />
        <input
          type="text"
          value={search}
          onChange={(e) => onSearch?.(e.target.value)}
          placeholder="Search vouchers, users..."
          className="w-full rounded-full border border-border-default bg-neutral-secondary-soft py-1.5 pl-9 pr-3 text-[13px] text-heading shadow-inset outline-none transition-colors placeholder:text-body-subtle focus:border-border-brand"
        />
      </div>

      <div className="ml-auto flex items-center gap-2.5 sm:gap-3">
        <button
          onClick={onToggleTheme}
          className="flex h-8 w-8 items-center justify-center rounded-full border border-border-default bg-neutral-secondary-soft text-body transition-colors hover:border-border-default-strong hover:text-heading"
          aria-label="Toggle theme"
        >
          {theme === 'dark' ? (
            <Sun className="h-4 w-4 text-fg-brand" />
          ) : (
            <Moon className="h-4 w-4 text-heading" />
          )}
        </button>
        <button
          className="relative flex h-8 w-8 items-center justify-center rounded-full border border-border-default bg-neutral-secondary-soft text-body transition-colors hover:border-border-default-strong hover:text-heading"
          aria-label="Notifications"
        >
          <Bell className="h-3.5 w-3.5" />
          <span className="absolute right-1.5 top-1.5 h-2 w-2 rounded-full bg-brand ring-2 ring-neutral-primary" />
        </button>
        <div className="flex h-8 w-8 cursor-pointer items-center justify-center rounded-full border border-border-default bg-neutral-primary-medium font-mono text-[11px] font-medium text-heading transition-colors hover:border-border-brand-subtle">
          A
        </div>
      </div>
    </header>
  )
}
