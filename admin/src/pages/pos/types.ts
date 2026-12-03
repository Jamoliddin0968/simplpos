import type { Customer } from '../../api/types'

export interface ScanResult {
  product_id: number
  product_name: string
  package_id: number
  package_name: string
  ratio: number | string
  quantity: number | string
  unit_price: number | string
  stock_quantity: number | string
  requires_marking: boolean
  is_weighted?: boolean
  /** tarozi shtrix-kodidan o'qilgan (miqdor koddan) */
  scale?: boolean
}

export interface CartLine {
  key: string
  product_id: number
  product_name: string
  package_id: number
  package_name: string
  ratio: number
  quantity: number
  /** Skanerdagi narx — quote kelguncha ko'rsatiladi */
  unit_price: number
  discount_amount: number
  requires_marking: boolean
  marking_codes: string[]
  weighted: boolean
  stock: number
}

export interface QuoteLine {
  product_id: number
  product_name: string
  package_id: number
  package_name: string
  quantity: number | string
  unit_price: number | string
  promotion: string | null
  promo_discount: number | string
  manual_discount: number | string
  total: number | string
  stock_quantity: number | string
}

export interface Quote {
  price_type: string
  subtotal: number | string
  items_discount: number | string
  receipt_promotion: string | null
  receipt_discount: number | string
  total: number | string
  vat_amount: number | string
  needs_approval: boolean
  lines: QuoteLine[]
}

export interface Approver {
  username: string
  pin: string
  name?: string
}

export type PosCustomer = Pick<
  Customer,
  'id' | 'full_name' | 'phone' | 'debt_balance' | 'debt_limit' | 'default_debt_days' | 'price_type_name'
>
