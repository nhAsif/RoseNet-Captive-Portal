// Reusable Bento UI primitives shared across all RoseNet Admin views.

export function Card({ className = '', children, clickable, hero = false, ...props }) {
  const isClickable = clickable || !!props.onClick
  return (
    <div
      className={`bento-tile ${hero ? 'bento-tile-hero' : ''} p-5 sm:p-6 ${
        isClickable ? 'cursor-pointer' : ''
      } ${className}`}
      {...props}
    >
      {children}
    </div>
  )
}

export function CardTitle({ icon: Icon, children, className = '' }) {
  return (
    <h3
      className={`mb-5 flex items-center gap-3 text-[15px] font-bold tracking-tight text-heading md:text-[17px] ${className}`}
    >
      {Icon && (
        <div className="flex items-center justify-center rounded-xl border border-border-brand-subtle bg-brand-softer p-1.5 text-fg-brand">
          <Icon className="h-4 w-4" />
        </div>
      )}
      {children}
    </h3>
  )
}

export function Button({
  className = '',
  children,
  variant = 'brand',
  size = 'base',
  ...props
}) {
  const sizeClasses = {
    xs: 'text-[12px] px-3 py-1.5',
    sm: 'text-[13px] px-3.5 py-2',
    base: 'text-[13px] px-4 py-2',
    lg: 'text-[15px] px-5 py-2.5',
    xl: 'text-[15px] px-6 py-3',
  }

  const variantClasses = {
    brand: 'btn-brand',
    secondary: 'btn-secondary',
    tertiary: 'btn-tertiary',
    success: 'btn-success',
    danger: 'btn-danger',
    warning: 'btn-warning',
    dark: 'btn-dark',
    ghost: 'btn-ghost',
  }

  return (
    <button
      className={`btn-base select-none outline-none ${
        sizeClasses[size] || sizeClasses.base
      } ${variantClasses[variant] || variantClasses.brand} ${className}`}
      {...props}
    >
      {children}
    </button>
  )
}

export function Input({ className = '', error, success, ...props }) {
  return (
    <input
      className={`w-full rounded-xl border bg-neutral-secondary-soft px-3.5 py-2.5 font-mono text-sm text-heading shadow-inset outline-none transition-all duration-150 placeholder:text-body-subtle focus:outline-none ${
        error
          ? 'border-danger focus:border-danger'
          : success
            ? 'border-success focus:border-success'
            : 'border-border-default hover:border-border-default-strong focus:border-border-brand'
      } disabled:cursor-not-allowed disabled:bg-neutral-tertiary disabled:text-fg-disabled ${className}`}
      {...props}
    />
  )
}

export function Select({ className = '', error, success, children, ...props }) {
  return (
    <select
      className={`w-full rounded-xl border bg-neutral-secondary-soft px-3.5 py-2.5 text-sm text-heading shadow-inset outline-none transition-all duration-150 focus:outline-none ${
        error
          ? 'border-danger focus:border-danger'
          : success
            ? 'border-success focus:border-success'
            : 'border-border-default hover:border-border-default-strong focus:border-border-brand'
      } disabled:cursor-not-allowed disabled:bg-neutral-tertiary disabled:text-fg-disabled ${className}`}
      {...props}
    >
      {children}
    </select>
  )
}

export function Field({ label, htmlFor, children, className = '' }) {
  return (
    <div className={`space-y-2 text-left ${className}`}>
      {label && (
        <label
          htmlFor={htmlFor}
          className="block font-mono text-[11px] font-medium uppercase tracking-[0.1em] text-body"
        >
          {label}
        </label>
      )}
      {children}
    </div>
  )
}

const chipStyles = {
  active: 'bg-success-soft text-fg-success border-border-success',
  expired: 'bg-danger-soft text-fg-danger border-border-danger',
  unused: 'bg-brand-softer text-fg-brand border-border-brand-subtle',
}

export function StatusChip({ status }) {
  const label = status.charAt(0).toUpperCase() + status.slice(1)
  return (
    <span
      className={`inline-block rounded-full border px-2.5 py-0.5 font-mono text-[11px] font-medium ${
        chipStyles[status] ||
        'border-border-default bg-neutral-primary-medium text-body'
      }`}
    >
      {label}
    </span>
  )
}
