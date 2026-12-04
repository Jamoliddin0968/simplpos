import { Card, Statistic, Tag, Typography } from 'antd'
import type { ReactNode } from 'react'
import { fmtMoney, fmtQty, num } from '../lib/format'

const STATUS: Record<string, [string, string]> = {
  draft: ['default', 'Qoralama'],
  counting: ['processing', 'Sanalmoqda'],
  completed: ['success', 'Yakunlangan'],
  received: ['success', 'Qabul qilingan'],
  approved: ['success', 'Tasdiqlangan'],
  cancelled: ['error', 'Bekor qilingan'],
  done: ['success', 'Bajarildi'],
  partially_returned: ['warning', 'Qisman qaytarilgan'],
  returned: ['purple', "To'liq qaytarilgan"],
  active: ['success', 'Faol'],
  open: ['processing', 'Ochiq'],
  closed: ['default', 'Yopilgan'],
}

export function StatusTag({ status }: { status: string }) {
  const [color, label] = STATUS[status] ?? ['default', status]
  return <Tag color={color}>{label}</Tag>
}

export function ActiveTag({ active }: { active: boolean }) {
  return active ? <Tag color="green">Faol</Tag> : <Tag>Nofaol</Tag>
}

export function YesNo({ value }: { value: boolean }) {
  return value ? <Tag color="blue">Ha</Tag> : <Typography.Text type="secondary">—</Typography.Text>
}

/** Pul: musbat/manfiy rangi bilan (ixtiyoriy). */
export function Money({ value, colored, strong }: { value: unknown; colored?: boolean; strong?: boolean }) {
  const n = num(value)
  const type = colored ? (n > 0 ? 'danger' : n < 0 ? 'success' : undefined) : undefined
  return (
    <Typography.Text type={type} strong={strong} style={{ whiteSpace: 'nowrap' }}>
      {fmtMoney(value)}
    </Typography.Text>
  )
}

export function Qty({ value, unit }: { value: unknown; unit?: string }) {
  return (
    <span style={{ whiteSpace: 'nowrap' }}>
      {fmtQty(value)}
      {unit ? ` ${unit}` : ''}
    </span>
  )
}

export function DaysLeftTag({ days }: { days: number | null | undefined }) {
  if (days === null || days === undefined) return <Typography.Text type="secondary">—</Typography.Text>
  if (days < 0) return <Tag color="red">{Math.abs(days)} kun o'tgan</Tag>
  if (days <= 7) return <Tag color="volcano">{days} kun</Tag>
  if (days <= 30) return <Tag color="orange">{days} kun</Tag>
  return <Tag color="green">{days} kun</Tag>
}

export function StatCard({
  title,
  value,
  money,
  suffix,
  extra,
  color,
  onClick,
}: {
  title: ReactNode
  value: unknown
  money?: boolean
  suffix?: ReactNode
  extra?: ReactNode
  color?: string
  onClick?: () => void
}) {
  return (
    <Card variant="borderless" hoverable={!!onClick} onClick={onClick} size="small" style={{ height: '100%' }}>
      <Statistic
        title={title}
        value={num(value)}
        groupSeparator=" "
        precision={money ? 0 : undefined}
        suffix={money ? "so'm" : suffix}
        valueStyle={color ? { color } : undefined}
      />
      {extra && <div style={{ marginTop: 4 }}>{extra}</div>}
    </Card>
  )
}

export const PAYMENT_TYPE: Record<string, string> = { cash: 'Naqd', card: 'Karta', online: 'Onlayn' }
export const WRITE_OFF_REASON: Record<string, string> = {
  expired: "Muddati o'tgan",
  damaged: 'Buzilgan',
  lost: "Yo'qolgan",
  internal_use: 'Ichki ehtiyoj',
  other: 'Boshqa',
}
export const PROMO_TYPE: Record<string, string> = {
  percent: 'Foiz chegirma',
  fixed_amount: 'Summa chegirma',
  buy_x_get_y: "N ta olsang M ta tekin",
  receipt_threshold: 'Chek summasiga chegirma',
  bundle: 'Komplekt narx',
}
export const SALE_STATUS: Record<string, string> = {
  completed: 'Yakunlangan',
  partially_returned: 'Qisman qaytarilgan',
  returned: "To'liq qaytarilgan",
  cancelled: 'Bekor qilingan',
}

export const MOVEMENT_STATUS: Record<string, string> = {
  done: 'Bajarildi',
  cancelled: 'Bekor qilingan',
}

export const MOVEMENT_TYPE: Record<string, string> = {
  purchase: 'Kirim',
  sale: 'Sotuv',
  sale_cancel: 'Sotuv bekor qilindi',
  sale_return: 'Mijoz qaytardi',
  supplier_return: "Ta'minotchiga qaytarildi",
  inventory: 'Inventarizatsiya',
  write_off: 'Hisobdan chiqarish',
  opening_balance: "Boshlang'ich qoldiq",
}
export const BATCH_SOURCE: Record<string, string> = {
  purchase: 'Kirim',
  inventory_surplus: 'Inventarizatsiya ortiqchasi',
  opening_balance: "Boshlang'ich qoldiq",
}
export const CUSTOMER_TX_TYPE: Record<string, string> = {
  sale_debt: 'Nasiya savdo',
  payment: "To'lov",
  sale_return: 'Qaytarish',
  sale_cancel: 'Chek bekor qilindi',
  payment_cancel: "To'lov bekor qilindi",
  adjustment: 'Tuzatish',
  opening_balance: "Boshlang'ich qoldiq",
}
export const SUPPLIER_TX_TYPE: Record<string, string> = {
  purchase: 'Kirim',
  payment: "To'lov",
  return: 'Qaytarish',
  purchase_cancel: 'Kirim bekor qilindi',
  payment_cancel: "To'lov bekor qilindi",
  adjustment: 'Tuzatish',
  opening_balance: "Boshlang'ich qoldiq",
}

export const toOptions = (m: Record<string, string>) => Object.entries(m).map(([value, label]) => ({ value, label }))
