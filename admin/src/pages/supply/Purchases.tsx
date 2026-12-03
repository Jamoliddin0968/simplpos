import { PlusOutlined } from '@ant-design/icons'
import { Button, Select, Table } from 'antd'
import { Link, useNavigate } from 'react-router-dom'
import type { Purchase, Supplier } from '../../api/types'
import { Money, StatusTag, toOptions } from '../../components/display'
import { DateRangeFilter, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDate, fmtDateTime } from '../../lib/format'

export const PURCHASE_STATUS = { draft: 'Qoralama', received: 'Qabul qilingan', cancelled: 'Bekor qilingan' }

export default function Purchases() {
  const navigate = useNavigate()
  const t = useTable<Purchase>('purchases/', { urlFilters: ['supplier', 'status'] })
  return (
    <Page
      title="Kirimlar (fakturalar)"
      extra={
        <Button type="primary" icon={<PlusOutlined />} onClick={() => navigate('/supply/purchases/new')}>
          Yangi kirim
        </Button>
      }
    >
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Raqam, faktura, ta'minotchi" />
        <RemoteSelect<Supplier>
          url="suppliers/"
          allowClear
          placeholder="Ta'minotchi"
          getLabel={(s) => s.name}
          value={t.filters.supplier ? Number(t.filters.supplier) : undefined}
          onChange={(v) => t.setFilter('supplier', v)}
        />
        <Select allowClear placeholder="Holati" style={{ width: 170 }} options={toOptions(PURCHASE_STATUS)} onChange={(v) => t.setFilter('status', v)} />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ created_at__date__gte: a, created_at__date__lte: b })} />
      </Toolbar>
      <Table<Purchase>
        {...t.tableProps}
        onRow={(r) => ({ onDoubleClick: () => navigate(`/supply/purchases/${r.id}`) })}
        columns={[
          { title: 'Raqam', dataIndex: 'number', render: (v, r) => <Link to={`/supply/purchases/${r.id}`}>{v}</Link> },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: "Ta'minotchi", dataIndex: 'supplier_name' },
          { title: 'Faktura', render: (_, r) => (r.invoice_number ? `${r.invoice_number} (${fmtDate(r.invoice_date)})` : '—') },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Qatorlar', render: (_, r) => r.items.length },
          { title: 'Summa', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: "To'langan", dataIndex: 'paid_amount', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Qabul qilgan', render: (_, r) => (r.received_by_name ? `${r.received_by_name}, ${fmtDateTime(r.received_at)}` : '—') },
          { title: 'Yaratgan', dataIndex: 'created_by_name' },
        ]}
      />
    </Page>
  )
}
