import { Select, Table, Typography } from 'antd'
import type { ProductListItem, StockMovement } from '../../api/types'
import { MOVEMENT_STATUS, MOVEMENT_TYPE, Qty, StatusTag, toOptions } from '../../components/display'
import { DateRangeFilter, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDateTime, num } from '../../lib/format'

export default function Movements() {
  const t = useTable<StockMovement>('stock-movements/', { urlFilters: ['product', 'batch'] })
  return (
    <Page title="Ombor harakatlari">
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Tovar nomi" />
        <RemoteSelect<ProductListItem>
          url="products/"
          allowClear
          placeholder="Tovar"
          getLabel={(p) => p.name}
          value={t.filters.product ? Number(t.filters.product) : undefined}
          onChange={(v) => t.setFilter('product', v)}
        />
        <Select allowClear placeholder="Harakat turi" style={{ width: 200 }} options={toOptions(MOVEMENT_TYPE)} onChange={(v) => t.setFilter('type', v)} />
        <Select allowClear placeholder="Holati" style={{ width: 160 }} options={toOptions(MOVEMENT_STATUS)} onChange={(v) => t.setFilter('status', v)} />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ created_at__date__gte: a, created_at__date__lte: b })} />
      </Toolbar>
      <Table<StockMovement>
        {...t.tableProps}
        columns={[
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Tovar', dataIndex: 'product_name' },
          { title: 'Turi', dataIndex: 'type_display' },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          {
            title: 'Miqdor',
            dataIndex: 'quantity',
            align: 'right',
            render: (v) => (
              <Typography.Text type={num(v) < 0 ? 'danger' : 'success'}>
                {num(v) > 0 ? '+' : ''}
                <Qty value={v} />
              </Typography.Text>
            ),
          },
          { title: 'Qoldiq (keyin)', dataIndex: 'balance_after', align: 'right', render: (v) => <Qty value={v} /> },
          { title: 'Partiya', dataIndex: 'batch', render: (v) => (v ? `#${v}` : '—') },
          { title: 'Hujjat', render: (_, r) => (r.document_type ? `${r.document_type} #${r.document_id}` : '—') },
          { title: 'Foydalanuvchi', dataIndex: 'user_name' },
        ]}
      />
    </Page>
  )
}
