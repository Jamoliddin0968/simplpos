import { StopOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Select, Table } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { Supplier, SupplierPayment } from '../../api/types'
import { Money, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { DateRangeFilter, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb } from '../../lib/feedback'
import { fmtDateTime } from '../../lib/format'

export default function SupplierPayments() {
  const t = useTable<SupplierPayment>('supplier-payments/')
  const qc = useQueryClient()
  const [cancelling, setCancelling] = useState<SupplierPayment | null>(null)
  return (
    <Page title="Ta'minotchiga to'lovlar">
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Raqam yoki ta'minotchi" />
        <RemoteSelect<Supplier> url="suppliers/" allowClear placeholder="Ta'minotchi" getLabel={(s) => s.name} onChange={(v) => t.setFilter('supplier', v)} />
        <Select
          allowClear
          placeholder="Holati"
          style={{ width: 160 }}
          options={[
            { value: 'active', label: 'Faol' },
            { value: 'cancelled', label: 'Bekor qilingan' },
          ]}
          onChange={(v) => t.setFilter('status', v)}
        />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ created_at__date__gte: a, created_at__date__lte: b })} />
      </Toolbar>
      <Table<SupplierPayment>
        {...t.tableProps}
        columns={[
          { title: 'Raqam', dataIndex: 'number' },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: "Ta'minotchi", dataIndex: 'supplier_name' },
          { title: 'Kirim', dataIndex: 'purchase_number', render: (v) => v ?? 'Umumiy' },
          { title: "To'lov usuli", dataIndex: 'payment_method_name' },
          { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: 'Smena', dataIndex: 'shift', render: (v) => (v ? `#${v}` : '—') },
          { title: "To'lagan", dataIndex: 'paid_by_name' },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Izoh', dataIndex: 'note' },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) =>
              r.status === 'active' && (
                <Button size="small" danger icon={<StopOutlined />} onClick={() => setCancelling(r)}>
                  Bekor qilish
                </Button>
              ),
          },
        ]}
      />
      <FormModal<{ reason: string }>
        open={!!cancelling}
        title={`To'lovni bekor qilish: ${cancelling?.number ?? ''}`}
        okText="Bekor qilish"
        okDanger
        onClose={() => setCancelling(null)}
        onSubmit={async (v) => {
          await api.post(`supplier-payments/${cancelling!.id}/cancel/`, v)
          fb.message.success("To'lov bekor qilindi")
          await qc.invalidateQueries()
        }}
      >
        <Form.Item name="reason" label="Sabab" rules={[{ required: true, message: 'Sababni kiriting' }]}>
          <Input.TextArea rows={2} />
        </Form.Item>
      </FormModal>
    </Page>
  )
}
