import { Select, Table, Tag } from 'antd'
import dayjs from 'dayjs'
import { Link, useNavigate } from 'react-router-dom'
import type { Customer, SaleListItem } from '../../api/types'
import { Money, StatusTag } from '../../components/display'
import { BoolSelect, DateRangeFilter, RefSelect, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDate, fmtDateTime, num } from '../../lib/format'

export function SalesTable({ fixedFilters }: { fixedFilters?: Record<string, unknown> }) {
  const navigate = useNavigate()
  const t = useTable<SaleListItem>('sales/', {
    filters: fixedFilters,
    urlFilters: fixedFilters ? [] : ['overdue', 'has_debt', 'status', 'cashier', 'customer', 'shift'],
  })
  return (
    <>
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Chek raqami, mijoz, telefon" />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ date_from: a, date_to: b })} />
        <Select
          allowClear
          placeholder="Holati"
          style={{ width: 160 }}
          options={[
            { value: 'completed', label: 'Yakunlangan' },
            { value: 'cancelled', label: 'Bekor qilingan' },
          ]}
          onChange={(v) => t.setFilter('status', v)}
        />
        <RefSelect<{ id: number; full_name: string }>
          url="users/cashiers/"
          allowClear
          placeholder="Kassir"
          getLabel={(u) => u.full_name}
          value={t.filters.cashier ? Number(t.filters.cashier) : undefined}
          onChange={(v) => t.setFilter('cashier', v)}
        />
        {!fixedFilters?.customer && (
          <RemoteSelect<Customer>
            url="customers/"
            allowClear
            placeholder="Mijoz"
            getLabel={(c) => `${c.full_name} (${c.phone})`}
            value={t.filters.customer ? Number(t.filters.customer) : undefined}
            onChange={(v) => t.setFilter('customer', v)}
          />
        )}
        <BoolSelect placeholder="Nasiya" yes="Qarzi bor" no="Hammasi" value={t.filters.has_debt} onChange={(v) => t.setFilter('has_debt', v === 'true' ? v : undefined)} />
        <BoolSelect placeholder="Muddat" yes="Muddati o'tgan" no="Hammasi" value={t.filters.overdue} onChange={(v) => t.setFilter('overdue', v === 'true' ? v : undefined)} />
      </Toolbar>
      <Table<SaleListItem>
        {...t.tableProps}
        onRow={(r) => ({ onDoubleClick: () => navigate(`/sales/list/${r.id}`) })}
        columns={[
          { title: 'Chek', dataIndex: 'number', render: (v, r) => <Link to={`/sales/list/${r.id}`}>{v}</Link> },
          { title: 'Sana', dataIndex: 'created_at', key: 'created_at', sorter: true, render: fmtDateTime },
          { title: 'Kassa', dataIndex: 'cash_register_name' },
          { title: 'Kassir', dataIndex: 'cashier_name' },
          { title: 'Mijoz', dataIndex: 'customer_name', render: (v, r) => (v ? <Link to={`/customers/list/${r.customer}`}>{v}</Link> : '—') },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          {
            title: 'Chegirma',
            align: 'right',
            render: (_, r) => {
              const d = num(r.items_discount) + num(r.receipt_discount)
              return d ? <Money value={d} /> : '—'
            },
          },
          { title: 'Summa', dataIndex: 'total_amount', key: 'total_amount', sorter: true, align: 'right', render: (v) => <Money value={v} strong /> },
          { title: "To'langan", dataIndex: 'paid_amount', align: 'right', render: (v) => <Money value={v} /> },
          {
            title: 'Qarz qoldig\'i',
            dataIndex: 'debt_remaining',
            align: 'right',
            render: (v, r) =>
              num(v) > 0 ? (
                <span>
                  <Money value={v} colored />{' '}
                  {r.debt_due_date && (
                    <Tag color={dayjs(r.debt_due_date).isBefore(dayjs(), 'day') ? 'red' : 'default'}>{fmtDate(r.debt_due_date)}</Tag>
                  )}
                </span>
              ) : (
                '—'
              ),
          },
        ]}
      />
    </>
  )
}

export default function Sales() {
  return (
    <Page title="Sotuvlar">
      <SalesTable />
    </Page>
  )
}
