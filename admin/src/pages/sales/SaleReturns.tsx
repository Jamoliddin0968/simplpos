import { Table } from 'antd'
import { Link } from 'react-router-dom'
import type { SaleReturn } from '../../api/types'
import { Money, Qty } from '../../components/display'
import { DateRangeFilter, RefSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDateTime } from '../../lib/format'

export default function SaleReturns() {
  const t = useTable<SaleReturn>('sale-returns/')
  return (
    <Page title="Qaytarishlar">
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Qaytarish yoki chek raqami" />
        <RefSelect<{ id: number; full_name: string }>
          url="users/cashiers/"
          allowClear
          placeholder="Xodim"
          getLabel={(u) => u.full_name}
          onChange={(v) => t.setFilter('user', v)}
        />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ created_at__date__gte: a, created_at__date__lte: b })} />
      </Toolbar>
      <Table<SaleReturn>
        {...t.tableProps}
        expandable={{
          expandedRowRender: (r) => (
            <Table
              size="small"
              rowKey="id"
              pagination={false}
              dataSource={r.items}
              columns={[
                { title: 'Tovar', dataIndex: 'product_name' },
                { title: 'Miqdor', dataIndex: 'quantity', align: 'right', render: (v) => <Qty value={v} /> },
                { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} /> },
              ]}
            />
          ),
        }}
        columns={[
          { title: 'Raqam', dataIndex: 'number' },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Chek', dataIndex: 'sale_number', render: (v, r) => <Link to={`/sales/list/${r.sale}`}>{v}</Link> },
          { title: 'Smena', dataIndex: 'shift', render: (v) => `#${v}` },
          { title: 'Xodim', dataIndex: 'user_name' },
          { title: 'Summa', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: 'Qarzdan ayirildi', dataIndex: 'debt_reduction_amount', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Pul qaytarildi', dataIndex: 'refund_amount', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Usul', dataIndex: 'refund_method_name', render: (v) => v ?? '—' },
          { title: 'Sabab', dataIndex: 'reason' },
        ]}
      />
    </Page>
  )
}
