import {
  Chart as ChartJS,
  CategoryScale,
  LinearScale,
  RadialLinearScale,
  BarElement,
  ArcElement,
  PointElement,
  LineElement,
  Tooltip,
  Legend,
  Filler,
} from 'chart.js'
import { Bar, Doughnut, Radar } from 'react-chartjs-2'

ChartJS.register(
  CategoryScale,
  LinearScale,
  RadialLinearScale,
  BarElement,
  ArcElement,
  PointElement,
  LineElement,
  Tooltip,
  Legend,
  Filler,
)

ChartJS.defaults.font.family = "'IBM Plex Mono', monospace"
ChartJS.defaults.font.size = 11

const getVar = (name, fallback) => {
  if (typeof window === 'undefined') return fallback
  return window.getComputedStyle(document.documentElement).getPropertyValue(name).trim() || fallback
}

export function SalesBarChart({ labels, data }) {
  const tickColor = getVar('--body-subtle', '#7c8496')
  const gridColor = getVar('--chart-grid', 'rgba(15, 23, 42, 0.06)')
  const tipBg = getVar('--bento-tile', '#ffffff')
  const tipBorder = getVar('--bento-border', '#e2e5ee')
  const tipTitle = getVar('--heading', '#11131a')
  const tipBody = getVar('--body', '#4b5263')

  return (
    <Bar
      data={{
        labels,
        datasets: [
          {
            label: 'Voucher Sales',
            data,
            backgroundColor: 'rgba(236, 72, 153, 0.24)',
            borderColor: '#ec4899',
            borderWidth: 1.5,
            borderRadius: 6,
            hoverBackgroundColor: 'rgba(236, 72, 153, 0.42)',
          },
        ],
      }}
      options={{
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { display: false },
          tooltip: {
            backgroundColor: tipBg,
            borderColor: tipBorder,
            borderWidth: 1,
            titleColor: tipTitle,
            bodyColor: tipBody,
          },
        },
        scales: {
          y: {
            beginAtZero: true,
            grid: { color: gridColor },
            ticks: { color: tickColor },
          },
          x: {
            grid: { display: false },
            ticks: { color: tickColor },
          },
        },
      }}
    />
  )
}

export function StatusDoughnutChart({ active, expired, unused }) {
  const tileBg = getVar('--bento-tile', '#ffffff')
  const bodyColor = getVar('--body', '#4b5263')
  const tipBg = getVar('--bento-tile', '#ffffff')
  const tipBorder = getVar('--bento-border', '#e2e5ee')
  const tipTitle = getVar('--heading', '#11131a')

  return (
    <Doughnut
      data={{
        labels: ['Active', 'Expired', 'Unused'],
        datasets: [
          {
            data: [active, expired, unused],
            backgroundColor: ['#2dd4bf', '#fb7185', '#f5b544'],
            borderColor: tileBg,
            borderWidth: 2,
            hoverOffset: 8,
          },
        ],
      }}
      options={{
        responsive: true,
        maintainAspectRatio: false,
        cutout: '74%',
        plugins: {
          legend: {
            position: 'bottom',
            labels: {
              color: bodyColor,
              usePointStyle: true,
              pointStyle: 'circle',
              padding: 16,
            },
          },
          tooltip: {
            backgroundColor: tipBg,
            borderColor: tipBorder,
            borderWidth: 1,
            titleColor: tipTitle,
            bodyColor: bodyColor,
          },
        },
      }}
    />
  )
}

export function TrafficRadarChart({ labels, data }) {
  const tileBg = getVar('--bento-tile', '#ffffff')
  const bodyColor = getVar('--body', '#4b5263')
  const headingColor = getVar('--heading', '#11131a')
  const gridColor = getVar('--chart-grid', 'rgba(15, 23, 42, 0.06)')
  const tipBg = getVar('--bento-tile', '#ffffff')
  const tipBorder = getVar('--bento-border', '#e2e5ee')

  return (
    <Radar
      data={{
        labels,
        datasets: [
          {
            label: 'Traffic',
            data,
            backgroundColor: 'rgba(139, 124, 255, 0.18)',
            borderColor: '#8b7cff',
            pointBackgroundColor: '#8b7cff',
            pointBorderColor: tileBg,
            pointHoverBackgroundColor: headingColor,
            borderWidth: 1.5,
          },
        ],
      }}
      options={{
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { display: false },
          tooltip: {
            backgroundColor: tipBg,
            borderColor: tipBorder,
            borderWidth: 1,
            titleColor: headingColor,
            bodyColor: bodyColor,
          },
        },
        scales: {
          r: {
            angleLines: { color: gridColor },
            grid: { color: gridColor },
            pointLabels: { color: bodyColor, font: { size: 10 } },
            ticks: { display: false },
          },
        },
      }}
    />
  )
}
