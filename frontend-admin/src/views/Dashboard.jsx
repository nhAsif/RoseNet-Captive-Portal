import { useEffect, useState } from 'react'
import { DollarSign, Users, CheckCircle, TrendingUp } from 'lucide-react'
import { api } from '../lib/api.js'
import { useCurrency } from '../lib/currency.js'
import { Card, CardTitle } from '../components/ui.jsx'
import {
  SalesBarChart,
  StatusDoughnutChart,
  TrafficRadarChart,
} from '../components/charts.jsx'

function StatCard({ title, value, icon: Icon, trend, variant = 'brand', hero = false }) {
  const accentClasses = {
    brand: 'border-border-brand-subtle bg-brand-softer text-fg-brand',
    purple: 'border-[#2dd4bf]/30 bg-[#2dd4bf]/15 text-[#0d9488] dark:text-[#2dd4bf]',
    success: 'border-border-warning-subtle bg-warning-soft text-fg-warning',
  }
  return (
    <Card hero={hero} className="relative h-full overflow-hidden">
      <div className="flex items-start justify-between gap-3">
        <div>
          <div className="mb-2 font-mono text-[11px] font-medium uppercase tracking-[0.12em] text-body-subtle">
            {title}
          </div>
          <div className="font-mono text-[30px] font-medium leading-none tracking-tight text-heading">
            {value}
          </div>
        </div>
        <div
          className={`flex items-center justify-center rounded-xl border p-2.5 ${
            accentClasses[variant] || accentClasses.brand
          }`}
        >
          <Icon className="h-5 w-5" />
        </div>
      </div>
      {trend != null && (
        <div className="mt-4 inline-flex items-center gap-1.5 rounded-full border border-border-success-subtle bg-success-soft px-2.5 py-0.5 font-mono text-[11px] font-medium text-fg-success">
          <TrendingUp className="h-3 w-3" />
          <span>{trend}</span>
        </div>
      )}
    </Card>
  )
}

export default function Dashboard({ onUnauthorized }) {
  const { currency } = useCurrency()
  const [stats, setStats] = useState(null)
  const [error, setError] = useState('')

  useEffect(() => {
    let active = true
    ;(async () => {
      try {
        const res = await api.stats()
        if (res.status === 401) return onUnauthorized()
        if (!res.ok) throw new Error('Failed to load dashboard stats')
        const data = await res.json()
        if (active) setStats(data)
      } catch (err) {
        if (active) setError(err.message)
      }
    })()
    return () => {
      active = false
    }
  }, [onUnauthorized])

  if (error) {
    return (
      <Card className="border-border-danger bg-danger-soft text-fg-danger">
        {error}
      </Card>
    )
  }
  if (!stats) {
    return <Card className="font-mono text-sm text-body-subtle">Loading dashboard stats…</Card>
  }

  const revenue = (stats.total_revenue || 0).toLocaleString()
  const topPlans = stats.top_plans || []

  return (
    <div className="grid grid-cols-1 gap-[18px] lg:grid-cols-12">
      <div className="lg:col-span-4 animate-fadeIn">
        <StatCard
          hero
          title="Total Revenue"
          value={`${currency}${revenue}`}
          icon={DollarSign}
          trend={`+${stats.revenue_trend || 0}%`}
          variant="brand"
        />
      </div>
      <div className="lg:col-span-4 animate-fadeIn">
        <StatCard
          title="Live Online Users"
          value={stats.live_users || 0}
          icon={Users}
          variant="purple"
        />
      </div>
      <div className="lg:col-span-4 animate-fadeIn">
        <StatCard
          title="Active Vouchers"
          value={stats.active_vouchers || 0}
          icon={CheckCircle}
          variant="success"
        />
      </div>

      <div className="lg:col-span-8 animate-fadeIn">
        <Card hero className="h-full">
          <CardTitle>Voucher Sales Statistics</CardTitle>
          <div className="h-64 sm:h-80">
            {stats.sales_stats && (
              <SalesBarChart
                labels={stats.sales_stats.labels}
                data={stats.sales_stats.data}
              />
            )}
          </div>
        </Card>
      </div>

      <div className="lg:col-span-4 animate-fadeIn">
        <Card className="h-full">
          <CardTitle>Voucher Status</CardTitle>
          <div className="h-56">
            {stats.voucher_status && (
              <StatusDoughnutChart
                active={stats.voucher_status.active}
                expired={stats.voucher_status.expired}
                unused={stats.voucher_status.unused}
              />
            )}
          </div>
        </Card>
      </div>

      <div className="lg:col-span-6 animate-fadeIn">
        <Card className="h-full">
          <CardTitle>Top Selling Plans</CardTitle>
          <ul className="space-y-2.5">
            {topPlans.length === 0 && (
              <li className="rounded-2xl border border-border-default bg-neutral-secondary-soft px-4 py-4 text-center font-mono text-xs text-body-subtle">
                No plan sales data available.
              </li>
            )}
            {topPlans.map((plan) => (
              <li
                key={plan.name}
                className="flex items-center justify-between rounded-2xl border border-border-default bg-neutral-secondary-soft px-4 py-3 text-sm transition-colors hover:border-border-brand-subtle"
              >
                <span className="font-semibold text-heading">{plan.name}</span>
                <span className="font-mono text-xs font-medium text-fg-brand">
                  ({plan.sales} sold)
                </span>
              </li>
            ))}
          </ul>
        </Card>
      </div>

      <div className="lg:col-span-6 animate-fadeIn">
        <Card className="h-full">
          <CardTitle>Traffic by Zone</CardTitle>
          <div className="h-56">
            {stats.traffic_by_zone && (
              <TrafficRadarChart
                labels={stats.traffic_by_zone.labels}
                data={stats.traffic_by_zone.data}
              />
            )}
          </div>
        </Card>
      </div>
    </div>
  )
}
