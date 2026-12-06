import axios, { CanceledError, type AxiosError, type InternalAxiosRequestConfig } from 'axios'

export const API_URL = (import.meta.env.VITE_API_URL || 'http://localhost:8000/api/v1').replace(/\/?$/, '/')

const ACCESS = 'pos_admin_access'
const REFRESH = 'pos_admin_refresh'
let authVersion = 0
let refreshing: Promise<string> | null = null

type SessionRequest = InternalAxiosRequestConfig & { _retry?: boolean; _authVersion?: number }

export const tokens = {
  get access() {
    return localStorage.getItem(ACCESS)
  },
  get refresh() {
    return localStorage.getItem(REFRESH)
  },
  set(access: string, refresh?: string) {
    localStorage.setItem(ACCESS, access)
    if (refresh) localStorage.setItem(REFRESH, refresh)
  },
  clear() {
    authVersion += 1
    refreshing = null
    localStorage.removeItem(ACCESS)
    localStorage.removeItem(REFRESH)
  },
}

const SHOP = 'pos_shop'

/**
 * Do'kon kodi (ko'p do'konli tizim). Foydalanuvchi uni yozmaydi: login javobida keladi, saqlanadi va
 * har so'rovga `X-Shop` sarlavhasi bilan yuboriladi — backend shu do'kon ma'lumotlariga o'tadi.
 */
export const shop = {
  get code() {
    return localStorage.getItem(SHOP) || ''
  },
  set(code: string | null | undefined) {
    if (code) localStorage.setItem(SHOP, code)
    else localStorage.removeItem(SHOP)
  },
}

/** Do'kon bo'yicha brauzer xotirasi kaliti: bitta brauzerda ikki do'kon ma'lumoti aralashmasin. */
export const shopKey = (key: string) => `${key}_${shop.code || 'default'}`

export const api = axios.create({ baseURL: API_URL })

api.interceptors.request.use((cfg) => {
  const request = cfg as SessionRequest
  request._authVersion ??= authVersion
  if (request._authVersion !== authVersion) throw new CanceledError('Session changed')
  const t = tokens.access
  if (t) cfg.headers.Authorization = `Bearer ${t}`
  if (shop.code) cfg.headers['X-Shop'] = shop.code
  return cfg
})

let onAuthLost: () => void = () => {}
export function setAuthLostHandler(fn: () => void) {
  onAuthLost = fn
}

const NO_REFRESH = ['auth/login/', 'auth/refresh/']

api.interceptors.response.use(
  (r) => {
    if ((r.config as SessionRequest)._authVersion !== authVersion) throw new CanceledError('Session changed')
    return r
  },
  async (error: AxiosError) => {
    const cfg = error.config as SessionRequest | undefined
    if (cfg && cfg._authVersion !== authVersion) return Promise.reject(new CanceledError('Session changed'))
    if (error.response?.status === 401 && cfg && !NO_REFRESH.some((u) => cfg.url?.startsWith(u))) {
      const refresh = tokens.refresh
      if (refresh && !cfg._retry) {
        cfg._retry = true
        const version = authVersion
        try {
          refreshing ??= axios
            .post(`${API_URL}auth/refresh/`, { refresh }, { headers: shop.code ? { 'X-Shop': shop.code } : {} })
            .then((r) => {
              if (version !== authVersion) throw new CanceledError('Session changed')
              tokens.set(r.data.access, r.data.refresh)
              return r.data.access as string
            })
            .finally(() => {
              if (version === authVersion) refreshing = null
            })
          const access = await refreshing
          cfg.headers.Authorization = `Bearer ${access}`
          return api(cfg)
        } catch {
          if (version !== authVersion) return Promise.reject(new CanceledError('Session changed'))
          // refresh ham ishlamadi — pastda login sahifasiga qaytaramiz
        }
      }
      tokens.clear()
      onAuthLost()
    }
    return Promise.reject(error)
  },
)

export interface Page<T> {
  count: number
  next: string | null
  previous: string | null
  results: T[]
}

/** Paginatsiyali ({results}) yoki oddiy massivni massivga keltiradi. */
export function toArray<T>(d: T[] | Page<T> | null | undefined): T[] {
  if (!d) return []
  return Array.isArray(d) ? d : (d.results ?? [])
}

export async function fetchAll<T>(url: string, params?: Record<string, unknown>): Promise<T[]> {
  const results: T[] = []
  for (let page = 1; ; page++) {
    const { data } = await api.get<T[] | Page<T>>(url, { params: { ...params, page_size: 500, page } })
    if (Array.isArray(data)) return data
    results.push(...data.results)
    if (!data.next) return results
  }
}

/** Bo'sh qiymatlarni olib tashlaydi (query params uchun). */
export function cleanParams(p: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {}
  for (const [k, v] of Object.entries(p)) {
    if (v === undefined || v === null || v === '') continue
    out[k] = typeof v === 'boolean' ? String(v) : v
  }
  return out
}
