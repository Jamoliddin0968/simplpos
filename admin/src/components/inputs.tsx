import { useQuery } from '@tanstack/react-query'
import { DatePicker, Input, InputNumber, Select, type InputNumberProps, type SelectProps } from 'antd'
import type { Dayjs } from 'dayjs'
import { forwardRef, useEffect, useMemo, useState, type ReactNode } from 'react'
import { api, toArray, type Page } from '../api/client'
import { useRefList } from '../hooks/useTable'
import { numberFormatter, numberParser, toApiDate } from '../lib/format'

type NumProps = Omit<InputNumberProps<string>, 'stringMode'>
export type NumInputRef = HTMLInputElement & { nativeElement: HTMLDivElement }

/** Pul kiritish: minglik ajratgich bilan, satr qiymat (decimal aniqligi uchun). */
export const MoneyInput = forwardRef<NumInputRef, NumProps>(function MoneyInput(props, ref) {
  return (
    <InputNumber<string>
      ref={ref}
      stringMode
      min="0"
      step="1000"
      style={{ width: '100%' }}
      formatter={numberFormatter}
      parser={numberParser}
      suffix="so'm"
      {...props}
    />
  )
})

export function QtyInput(props: NumProps) {
  return <InputNumber<string> stringMode min="0" step="1" style={{ width: '100%' }} {...props} />
}

export function SearchBox({
  onSearch,
  placeholder = 'Qidirish...',
  width = 260,
}: {
  onSearch: (v: string) => void
  placeholder?: string
  width?: number
}) {
  const [v, setV] = useState('')
  useEffect(() => {
    const t = setTimeout(() => onSearch(v.trim()), 400)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [v])
  return <Input.Search allowClear placeholder={placeholder} style={{ width }} value={v} onChange={(e) => setV(e.target.value)} onSearch={(s) => onSearch(s.trim())} />
}

/** Ha/Yo'q filtr. Qiymat: 'true' | 'false' | undefined */
export function BoolSelect({
  value,
  onChange,
  placeholder,
  yes = 'Ha',
  no = "Yo'q",
  width = 160,
}: {
  value?: unknown
  onChange: (v: string | undefined) => void
  placeholder: string
  yes?: string
  no?: string
  width?: number
}) {
  return (
    <Select
      allowClear
      placeholder={placeholder}
      style={{ width }}
      value={value === undefined || value === null || value === '' ? undefined : String(value)}
      onChange={(v) => onChange(v)}
      options={[
        { value: 'true', label: yes },
        { value: 'false', label: no },
      ]}
    />
  )
}

/** Kichik ma'lumotnomadan tanlash (butun ro'yxat yuklanadi). */
export function RefSelect<T extends { id: number }>({
  url,
  params,
  getLabel,
  filter,
  ...rest
}: Omit<SelectProps, 'options'> & {
  url: string
  params?: Record<string, unknown>
  getLabel: (r: T) => string
  filter?: (r: T) => boolean
}) {
  const { data, isLoading } = useRefList<T>(url, params)
  const options = useMemo(
    () => (data ?? []).filter((r) => !filter || filter(r)).map((r) => ({ value: r.id, label: getLabel(r) })),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [data],
  )
  return (
    <Select
      showSearch
      optionFilterProp="label"
      loading={isLoading}
      options={options}
      style={{ minWidth: 180 }}
      {...rest}
    />
  )
}

/** Serverda qidiruvli tanlash (?search=) — tovar, mijoz, ta'minotchi uchun. */
export function RemoteSelect<T extends { id: number }>({
  url,
  params,
  getLabel,
  value,
  onChange,
  initialLabel,
  ...rest
}: Omit<SelectProps, 'options' | 'onChange' | 'value'> & {
  url: string
  params?: Record<string, unknown>
  getLabel: (r: T) => ReactNode
  value?: number | null
  onChange?: (v: number | undefined, row?: T) => void
  initialLabel?: ReactNode
}) {
  const [search, setSearch] = useState('')
  const [debounced, setDebounced] = useState('')
  useEffect(() => {
    const t = setTimeout(() => setDebounced(search), 300)
    return () => clearTimeout(t)
  }, [search])
  const { data, isFetching } = useQuery({
    queryKey: ['remote', url, params ?? {}, debounced],
    queryFn: () =>
      api
        .get<T[] | Page<T>>(url, { params: { page_size: 20, search: debounced || undefined, ...params } })
        .then((r) => toArray(r.data)),
    staleTime: 15_000,
  })
  const rows = data ?? []
  const options = rows.map((r) => ({ value: r.id, label: getLabel(r) }))
  if (value && !rows.some((r) => r.id === value)) options.unshift({ value, label: initialLabel ?? `#${value}` })
  return (
    <Select
      showSearch
      filterOption={false}
      onSearch={setSearch}
      loading={isFetching}
      options={options}
      value={value ?? undefined}
      onChange={(v) => onChange?.(v, rows.find((r) => r.id === v))}
      notFoundContent={isFetching ? 'Yuklanmoqda...' : 'Topilmadi'}
      style={{ minWidth: 220 }}
      {...rest}
    />
  )
}

export function DateRangeFilter({
  onChange,
  value,
}: {
  onChange: (from?: string, to?: string) => void
  value?: [Dayjs | null, Dayjs | null] | null
}) {
  return (
    <DatePicker.RangePicker
      format="DD.MM.YYYY"
      value={value}
      allowEmpty={[true, true]}
      onChange={(r) => onChange(toApiDate(r?.[0]), toApiDate(r?.[1]))}
    />
  )
}
