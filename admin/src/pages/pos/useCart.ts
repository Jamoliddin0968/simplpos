import { isAxiosError } from 'axios'
import { useCallback, useEffect, useState } from 'react'
import { api } from '../../api/client'
import { errorText } from '../../lib/feedback'
import { num } from '../../lib/format'
import type { Approver, CartLine, PosCustomer, Quote, ScanResult } from './types'

let seq = 0
const newKey = () => `l${Date.now()}_${seq++}`

export const APPROVAL_TEXT = 'Chegirma limitdan oshdi'
/** Server `total_changed` xatosi matni boshlanishi (narx quote va sotuv orasida o'zgargan). */
export const TOTAL_CHANGED_TEXT = "Chek summasi o'zgardi"

interface Saved {
  lines: CartLine[]
  customer: PosCustomer | null
  receiptDiscount: number
}

function load(key?: string): Saved | null {
  if (!key) return null
  try {
    const raw = localStorage.getItem(key)
    return raw ? (JSON.parse(raw) as Saved) : null
  } catch {
    return null
  }
}

/**
 * Savat holati va backend orqali jonli hisob (narx, aksiya, chegirma).
 * `storageKey` berilsa, savat brauzerda saqlanadi — sahifa yangilansa ham yo'qolmaydi
 * (tasdiqlovchi PIN saqlanmaydi).
 */
export function useCart(storageKey?: string, shiftId?: number) {
  const [saved] = useState(() => load(storageKey))
  const [lines, setLines] = useState<CartLine[]>(saved?.lines ?? [])
  const [customer, setCustomer] = useState<PosCustomer | null>(saved?.customer ?? null)
  const [receiptDiscount, setReceiptDiscount] = useState(saved?.receiptDiscount ?? 0)
  const [approver, setApprover] = useState<Approver | null>(null)
  const [quote, setQuote] = useState<Quote | null>(null)
  const [quoteError, setQuoteError] = useState<string | null>(null)
  const [quoting, setQuoting] = useState(false)
  const [revision, setRevision] = useState(0)
  /** Savat o'zgarmagan bo'lsa ham qayta hisoblash (masalan, narx o'zgargani aniqlanganda). */
  const requote = useCallback(() => setRevision((r) => r + 1), [])

  const payloadItems = useCallback(
    (ls: CartLine[] = lines) =>
      ls.map((l) => ({
        package_id: l.package_id,
        quantity: String(l.quantity),
        discount_amount: String(l.discount_amount || 0),
        marking_codes: l.marking_codes,
      })),
    [lines],
  )

  useEffect(() => {
    if (!storageKey) return
    if (!lines.length && !customer && !receiptDiscount) localStorage.removeItem(storageKey)
    else localStorage.setItem(storageKey, JSON.stringify({ lines, customer, receiptDiscount } satisfies Saved))
  }, [storageKey, lines, customer, receiptDiscount])

  // Jonli hisob
  useEffect(() => {
    if (!lines.length) {
      setQuote(null)
      setQuoteError(null)
      return
    }
    let cancelled = false
    setQuoting(true)
    const t = setTimeout(async () => {
      try {
        const { data } = await api.post<Quote>('sales/quote/', {
          shift_id: shiftId,
          items: payloadItems(),
          customer_id: customer?.id ?? null,
          receipt_discount: String(receiptDiscount || 0),
          approver_username: approver?.username || undefined,
          approver_pin: approver?.pin || undefined,
        })
        if (cancelled) return
        setQuote(data)
        setQuoteError(null)
      } catch (e) {
        if (cancelled) return
        setQuote(null)
        setQuoteError(errorText(e))
        if (isAxiosError(e) && approver && e.response?.status === 400 && JSON.stringify(e.response.data).includes('approver_pin')) {
          setApprover(null)
        }
      } finally {
        if (!cancelled) setQuoting(false)
      }
    }, 250)
    return () => {
      clearTimeout(t)
      cancelled = true
    }
  }, [lines, customer, receiptDiscount, approver, payloadItems, shiftId, revision])

  const addScan = useCallback((s: ScanResult, weighted: boolean) => {
    const qty = num(s.quantity) || 1
    setLines((prev) => {
      const same = !weighted && prev.find((l) => l.package_id === s.package_id)
      if (same) {
        return prev.map((l) => (l === same ? { ...l, quantity: +(l.quantity + qty).toFixed(3) } : l))
      }
      return [
        ...prev,
        {
          key: newKey(),
          product_id: s.product_id,
          product_name: s.product_name,
          package_id: s.package_id,
          package_name: s.package_name,
          ratio: num(s.ratio) || 1,
          quantity: qty,
          unit_price: num(s.unit_price),
          discount_amount: 0,
          requires_marking: s.requires_marking,
          marking_codes: [],
          weighted,
          stock: num(s.stock_quantity),
        },
      ]
    })
  }, [])

  const update = useCallback((key: string, patch: Partial<CartLine>) => {
    setLines((prev) => prev.map((l) => (l.key === key ? { ...l, ...patch } : l)))
  }, [])

  const remove = useCallback((key: string) => setLines((prev) => prev.filter((l) => l.key !== key)), [])

  const clear = useCallback(() => {
    setLines([])
    setCustomer(null)
    setReceiptDiscount(0)
    setApprover(null)
    setQuote(null)
    setQuoteError(null)
  }, [])

  const needsApproval = !!quoteError?.startsWith(APPROVAL_TEXT)
  const missingMarkings = lines.filter((l) => l.requires_marking && l.marking_codes.length !== Math.round(l.quantity))

  return {
    lines,
    customer,
    setCustomer,
    receiptDiscount,
    setReceiptDiscount,
    approver,
    setApprover,
    quote,
    quoteError,
    quoting: lines.length > 0 && quoting,
    needsApproval,
    missingMarkings,
    addScan,
    update,
    remove,
    clear,
    payloadItems,
    requote,
  }
}

export type Cart = ReturnType<typeof useCart>
