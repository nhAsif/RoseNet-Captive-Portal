import { useState } from 'react'
import { Flower2, Heart, Lock, Eye, EyeOff, Loader2, Sun, Moon, ShieldAlert } from 'lucide-react'
import { api } from '../lib/api.js'
import { Button, Field } from './ui.jsx'

export default function Login({ onSuccess, theme, onToggleTheme }) {
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(false)
  const [showPassword, setShowPassword] = useState(false)

  const submit = async (e) => {
    e.preventDefault()
    setError('')
    setLoading(true)
    try {
      const res = await api.login(password)
      if (!res.ok) {
        const data = await res.json().catch(() => ({}))
        throw new Error(data.error || 'Login failed')
      }
      onSuccess()
    } catch (err) {
      setError(err.message)
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="relative flex min-h-screen w-full items-center justify-center overflow-hidden bg-neutral-secondary-soft px-4 transition-colors duration-200">
      {onToggleTheme && (
        <div className="absolute right-6 top-6 z-20">
          <button
            type="button"
            onClick={onToggleTheme}
            className="flex h-9 w-9 items-center justify-center rounded-full border border-border-default bg-neutral-primary text-body shadow-xs transition-colors hover:border-border-brand-subtle hover:text-heading"
            aria-label="Toggle theme"
          >
            {theme === 'dark' ? (
              <Sun className="h-4 w-4 text-fg-brand" />
            ) : (
              <Moon className="h-4 w-4 text-heading" />
            )}
          </button>
        </div>
      )}

      <div className="bento-tile bento-tile-hero relative z-10 w-full max-w-[420px] overflow-hidden p-8 text-center sm:p-10 animate-fadeIn">
        {/* Brand Logo Container */}
        <div className="mx-auto mb-6 flex h-14 w-14 items-center justify-center rounded-2xl bg-brand text-white shadow-[inset_0_1px_0_rgba(255,255,255,0.28),0_12px_28px_-8px_rgba(236,72,153,0.5)]">
          <Flower2 className="h-7 w-7" />
        </div>

        {/* Branding header */}
        <h1 className="mb-1.5 text-2xl font-extrabold tracking-tight text-heading">
          Rose<span className="text-fg-brand">Net</span> Admin
        </h1>
        <p className="mb-8 font-mono text-[11px] font-medium uppercase tracking-[0.14em] text-body-subtle">
          CONSOLE PASSWORD REQUIRED
        </p>

        {/* Login Form */}
        <form onSubmit={submit} className="space-y-5 text-left">
          <Field label="Console Password" htmlFor="password">
            <div className="relative">
              <div className="pointer-events-none absolute inset-y-0 left-0 flex items-center pl-3.5 text-body-subtle">
                <Lock className="h-4 w-4" />
              </div>
              <input
                id="password"
                type={showPassword ? 'text' : 'password'}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••"
                autoComplete="current-password"
                required
                className="w-full rounded-xl border border-border-default bg-neutral-secondary-soft py-3 pl-10 pr-10 font-mono text-sm text-heading shadow-inset outline-none transition-colors placeholder:text-body-subtle hover:border-border-default-strong focus:border-border-brand"
              />
              <button
                type="button"
                onClick={() => setShowPassword(!showPassword)}
                className="absolute inset-y-0 right-0 flex items-center pr-3.5 text-body-subtle transition-colors hover:text-heading focus:outline-none"
                aria-label={showPassword ? 'Hide password' : 'Show password'}
              >
                {showPassword ? (
                  <EyeOff className="h-4 w-4" />
                ) : (
                  <Eye className="h-4 w-4" />
                )}
              </button>
            </div>
          </Field>

          <Button
            type="submit"
            size="lg"
            className="mt-2 w-full font-semibold tracking-wide"
            disabled={loading}
          >
            {loading ? (
              <span className="flex items-center justify-center gap-2">
                <Loader2 className="h-4 w-4 animate-spin" />
                <span>AUTHORIZING...</span>
              </span>
            ) : (
              <span>AUTHENTICATE</span>
            )}
          </Button>

          {error && (
            <div className="flex items-center gap-2.5 rounded-2xl border border-border-danger bg-danger-soft p-3.5 font-mono text-xs text-fg-danger animate-fadeIn">
              <ShieldAlert className="h-4 w-4 shrink-0" />
              <span>{error}</span>
            </div>
          )}
        </form>
      </div>

      {/* Footer */}
      <footer className="absolute bottom-6 left-0 right-0 z-10 flex select-none flex-col items-center justify-center gap-1 text-center text-xs text-body-subtle">
        <p className="flex items-center gap-1 font-medium">
          made with <Heart className="mx-0.5 inline h-3.5 w-3.5 fill-danger text-danger" /> by{' '}
          <a
            href="https://github.com/nhAsif"
            target="_blank"
            rel="noopener noreferrer"
            className="font-semibold text-heading underline decoration-border-default-medium underline-offset-2 transition-colors hover:text-fg-brand"
          >
            nhAsif
          </a>
        </p>
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-body-subtle">
          powered by <span className="text-fg-brand">openwrt</span>
        </p>
      </footer>
    </div>
  )
}
