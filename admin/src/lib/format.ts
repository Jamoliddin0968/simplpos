import dayjs, { type Dayjs } from 'dayjs'

/** Serializerlardan keladigan "12000.00" satrlarni ham, JSON sonlarni ham songa aylantiradi. */
export function num(v: unknown): number {
  if (v === null || v === undefined || v === '') return 0
  const n = Number(v)
  return Number.isFinite(n) ? n : 0
}

const group = (s: string) => s.replace(/\B(?=(\d{3})+(?!\d))/g, ' ')

export function fmtNum(v: unknown, maxFrac = 2): string {
  if (v === null || v === undefined || v === '') return '—'
  const n = num(v)
  let s = Math.abs(n).toFixed(maxFrac)
  if (s.includes('.')) s = s.replace(/0+$/, '').replace(/\.$/, '')
  const [i, f] = s.split('.')
  return (n < 0 ? '-' : '') + group(i) + (f ? '.' + f : '')
}

export function fmtMoney(v: unknown): string {
  if (v === null || v === undefined || v === '') return '—'
  return `${fmtNum(v, 2)} so'm`
}

export const fmtQty = (v: unknown) => fmtNum(v, 3)

export function fmtDate(v: unknown): string {
  if (!v) return '—'
  const d = dayjs(v as string)
  return d.isValid() ? d.format('DD.MM.YYYY') : String(v)
}

export function fmtDateTime(v: unknown): string {
  if (!v) return '—'
  const d = dayjs(v as string)
  return d.isValid() ? d.format('DD.MM.YYYY HH:mm') : String(v)
}

/** InputNumber uchun minglik ajratgich. */
export const numberFormatter = (v: string | number | undefined) => {
  if (v === undefined || v === null || v === '') return ''
  const [i, f] = String(v).split('.')
  return group(i) + (f !== undefined ? '.' + f : '')
}
export const numberParser = (v: string | undefined) => (v ?? '').replace(/\s/g, '').replace(',', '.')

export const toApiDate = (d: Dayjs | null | undefined) => (d ? d.format('YYYY-MM-DD') : undefined)
