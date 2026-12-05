import { useQueryClient } from '@tanstack/react-query'
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from 'react'
import { useNavigate } from 'react-router-dom'
import { api, setAuthLostHandler, shop, tokens } from '../api/client'
import type { Me } from '../api/types'

export type Perm = string | string[] | undefined

/**
 * Boshqaruv (admin panel) ruxsatlari. Bularning birortasi ham bo'lmagan, lekin sotuv qila oladigan
 * foydalanuvchi — "faqat kassir": u tizimga kirganda to'g'ridan-to'g'ri kassa ekraniga (/pos) o'tadi.
 */
const BACK_OFFICE_PERMS = [
  'product.manage', 'price.change', 'category.manage', 'promotion.manage', 'cashbox.manage',
  'expense.manage', 'supplier.manage', 'purchase.create', 'purchase.receive', 'supplier.payment',
  'supplier.return', 'inventory.manage', 'write_off.create', 'write_off.approve', 'report.sales',
  'report.profit', 'report.stock', 'report.cashier', 'user.manage', 'role.manage', 'settings.manage',
  'audit.view',
]

interface AuthCtx {
  user: Me | null
  loading: boolean
  login: (username: string, password: string) => Promise<void>
  logout: () => void
  /** Ruxsat bormi. Massiv berilsa — kamida bittasi yetarli. */
  can: (perm: Perm) => boolean
  /** Faqat sotuv ruxsati bor (boshqaruv ruxsatlari yo'q) foydalanuvchi */
  cashierOnly: boolean
}

const Ctx = createContext<AuthCtx | null>(null)

export function AuthProvider({ children }: { children: ReactNode }) {
  const qc = useQueryClient()
  const [user, setUser] = useState<Me | null>(null)
  const [loading, setLoading] = useState(!!tokens.access)

  useEffect(() => {
    setAuthLostHandler(() => setUser(null))
    if (!tokens.access) return
    api
      .get<Me>('auth/me/')
      .then((r) => setUser(r.data))
      .catch(() => {
        tokens.clear()
        setUser(null)
      })
      .finally(() => setLoading(false))
  }, [])

  const login = useCallback(async (username: string, password: string) => {
    // Do'kon login bo'yicha aniqlanadi — eski do'kon kodini yubormaymiz
    shop.set(null)
    const { data } = await api.post('auth/login/', { username, password })
    shop.set(data.user?.shop?.code)
    tokens.set(data.access, data.refresh)
    setUser(data.user)
  }, [])

  const navigate = useNavigate()
  // Qo'lda chiqish: login sahifasi oldingi foydalanuvchining sahifasini eslab qolmasin —
  // keyingi kirgan odam o'z bosh sahifasiga tushadi (kassir — /pos, boshqalar — panel).
  // Sessiya muddati tugaganda esa (setAuthLostHandler) manzil saqlanadi.
  const logout = useCallback(() => {
    tokens.clear()
    setUser(null)
    qc.clear()
    navigate('/login', { replace: true })
  }, [qc, navigate])

  const can = useCallback(
    (perm: Perm) => {
      if (!perm) return true
      if (!user) return false
      if (user.is_superuser) return true
      const list = Array.isArray(perm) ? perm : [perm]
      return list.some((p) => user.permissions.includes(p))
    },
    [user],
  )

  const cashierOnly = !!user && can('sale.create') && !can(BACK_OFFICE_PERMS)

  const value = useMemo(
    () => ({ user, loading, login, logout, can, cashierOnly }),
    [user, loading, login, logout, can, cashierOnly],
  )
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>
}

export function useAuth() {
  const c = useContext(Ctx)
  if (!c) throw new Error('AuthProvider topilmadi')
  return c
}

/** Ruxsat bo'lmasa hech narsa ko'rsatmaydi. */
export function Can({ perm, children }: { perm: Perm; children: ReactNode }) {
  const { can } = useAuth()
  return can(perm) ? <>{children}</> : null
}
