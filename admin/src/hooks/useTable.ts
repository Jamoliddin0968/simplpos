import { keepPreviousData, useQuery } from '@tanstack/react-query'
import type { TableProps } from 'antd'
import { useMemo, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { api, cleanParams, fetchAll, type Page } from '../api/client'

export interface UseTableOptions {
  /** Boshlang'ich filtrlar. */
  filters?: Record<string, unknown>
  /** URL ?key=... dan o'qiladigan filtr kalitlari (dashboard havolalari uchun). */
  urlFilters?: string[]
  pageSize?: number
  ordering?: string
  enabled?: boolean
}

/**
 * Paginatsiyali (yoki oddiy massiv qaytaradigan) ro'yxat uchun umumiy hook:
 * sahifa, qidiruv, filtrlar, tartiblash va antd Table props.
 */
export function useTable<T extends object>(url: string, opts: UseTableOptions = {}) {
  const [sp] = useSearchParams()
  const [page, setPage] = useState(1)
  const [pageSize, setPageSize] = useState(opts.pageSize ?? 20)
  const [search, setSearchState] = useState('')
  const [ordering, setOrdering] = useState<string | undefined>(opts.ordering)
  const [filters, setFiltersState] = useState<Record<string, unknown>>(() => {
    const init: Record<string, unknown> = { ...opts.filters }
    for (const k of opts.urlFilters ?? []) {
      const v = sp.get(k)
      if (v !== null) init[k] = v
    }
    return init
  })

  const params = cleanParams({ page, page_size: pageSize, search: search || undefined, ordering, ...filters })
  const q = useQuery({
    queryKey: [url, params],
    queryFn: () => api.get<T[] | Page<T>>(url, { params }).then((r) => r.data),
    placeholderData: keepPreviousData,
    enabled: opts.enabled ?? true,
  })

  const raw = q.data
  const isArray = Array.isArray(raw)
  const rows = useMemo(() => {
    if (!raw) return [] as T[]
    if (Array.isArray(raw)) {
      if (!search) return raw
      const s = search.toLowerCase()
      return raw.filter((r) => JSON.stringify(r).toLowerCase().includes(s))
    }
    return raw.results ?? []
  }, [raw, search])
  const total = isArray ? rows.length : ((raw as Page<T> | undefined)?.count ?? 0)

  const tableProps: TableProps<T> = {
    rowKey: 'id',
    dataSource: rows,
    loading: q.isFetching,
    size: 'middle',
    scroll: { x: 'max-content' },
    pagination: isArray
      ? { pageSize: 50, hideOnSinglePage: true, showSizeChanger: false }
      : {
          current: page,
          pageSize,
          total,
          showSizeChanger: true,
          pageSizeOptions: [20, 50, 100],
          showTotal: (t) => `Jami: ${t}`,
          onChange: (p, s) => {
            setPage(s !== pageSize ? 1 : p)
            setPageSize(s)
          },
        },
    onChange: (_p, _f, sorter, extra) => {
      if (extra.action !== 'sort') return
      const s = Array.isArray(sorter) ? sorter[0] : sorter
      const key = s?.columnKey ?? (Array.isArray(s?.field) ? s.field.join('__') : s?.field)
      if (s?.order && key) setOrdering((s.order === 'descend' ? '-' : '') + String(key))
      else setOrdering(opts.ordering)
      setPage(1)
    },
  }

  return {
    rows,
    total,
    tableProps,
    search,
    setSearch: (v: string) => {
      setSearchState(v)
      setPage(1)
    },
    filters,
    setFilter: (key: string, value: unknown) => {
      setFiltersState((f) => ({ ...f, [key]: value }))
      setPage(1)
    },
    setFilters: (patch: Record<string, unknown>) => {
      setFiltersState((f) => ({ ...f, ...patch }))
      setPage(1)
    },
    refetch: q.refetch,
    query: q,
  }
}

export type TableState<T extends object> = ReturnType<typeof useTable<T>>

/** Kichik ma'lumotnomalar (kategoriya, birlik, to'lov usuli...) uchun. */
export function useRefList<T>(url: string, params?: Record<string, unknown>, enabled = true) {
  return useQuery({
    queryKey: ['ref', url, params ?? {}],
    queryFn: () => fetchAll<T>(url, params),
    staleTime: 60_000,
    enabled,
  })
}
