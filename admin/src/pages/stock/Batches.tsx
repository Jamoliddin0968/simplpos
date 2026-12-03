import { Select, Table } from 'antd'
import type { Batch, ProductListItem } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { BATCH_SOURCE, DaysLeftTag, Money, Qty, toOptions } from '../../components/display'
import { BoolSelect, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDate, fmtDateTime } from '../../lib/format'

export default function Batches() {
  const { can } = useAuth()
  const t = useTable<Batch>('batches/', { urlFilters: ['expiring', 'product', 'available'], filters: { available: 'true' } })
  return (
    <Page title="Partiyalar">
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Tovar yoki partiya raqami" />
        <RemoteSelect<ProductListItem>
          url="products/"
          allowClear
          placeholder="Tovar"
          getLabel={(p) => p.name}
          value={t.filters.product ? Number(t.filters.product) : undefined}
          onChange={(v) => t.setFilter('product', v)}
        />
        <BoolSelect placeholder="Qoldiq" yes="Qoldig'i bor" no="Tugagan" value={t.filters.available} onChange={(v) => t.setFilter('available', v)} />
        <BoolSelect
          placeholder="Muddat"
          yes="Muddati yaqin / o'tgan"
          no="Hammasi"
          width={200}
          value={t.filters.expiring}
          onChange={(v) => t.setFilter('expiring', v === 'true' ? v : undefined)}
        />
        <Select allowClear placeholder="Manba" style={{ width: 200 }} options={toOptions(BATCH_SOURCE)} onChange={(v) => t.setFilter('source', v)} />
      </Toolbar>
      <Table<Batch>
        {...t.tableProps}
        columns={[
          { title: 'ID', dataIndex: 'id', width: 70 },
          { title: 'Tovar', dataIndex: 'product_name' },
          { title: 'Partiya raqami', dataIndex: 'batch_number', render: (v) => v || '—' },
          { title: 'Manba', dataIndex: 'source', render: (v) => BATCH_SOURCE[v] ?? v },
          { title: 'Qabul qilingan', dataIndex: 'received_at', key: 'received_at', sorter: true, render: fmtDateTime },
          { title: 'Yaroqlilik muddati', dataIndex: 'expiry_date', key: 'expiry_date', sorter: true, render: fmtDate },
          { title: 'Qolgan kun', dataIndex: 'days_left', render: (v) => <DaysLeftTag days={v} /> },
          { title: 'Boshlang\'ich', dataIndex: 'initial_quantity', align: 'right', render: (v) => <Qty value={v} /> },
          { title: 'Qoldiq', dataIndex: 'remaining_quantity', key: 'remaining_quantity', sorter: true, align: 'right', render: (v) => <Qty value={v} /> },
          ...(can('stock.view_cost')
            ? [{ title: 'Tannarx', dataIndex: 'cost_price', align: 'right' as const, render: (v: string) => <Money value={v} /> }]
            : []),
        ]}
      />
    </Page>
  )
}
