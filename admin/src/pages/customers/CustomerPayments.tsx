import { StopOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Select, Space, Table, Tag } from 'antd'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../../api/client'
import type { Customer, CustomerPayment } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { DateRangeFilter, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb } from '../../lib/feedback'
import { fmtDateTime, fmtMoney } from '../../lib/format'

export function CustomerPaymentsTable({ customerId }: { customerId?: number }) {
  const { can } = useAuth()
  const qc = useQueryClient()
  const t = useTable<CustomerPayment>('customer-payments/', { filters: customerId ? { customer: customerId } : {} })
  const [cancelling, setCancelling] = useState<CustomerPayment | null>(null)
  return (
    <>
      <Toolbar>
        {!customerId && (
          <>
            <SearchBox onSearch={t.setSearch} placeholder="Raqam, mijoz, telefon" />
            <RemoteSelect<Customer>
              url="customers/"
              allowClear
              placeholder="Mijoz"
              getLabel={(c) => `${c.full_name} (${c.phone})`}
              onChange={(v) => t.setFilter('customer', v)}
            />
          </>
        )}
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
      <Table<CustomerPayment>
        {...t.tableProps}
        columns={[
          { title: 'Raqam', dataIndex: 'number' },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          ...(customerId
            ? []
            : [
                {
                  title: 'Mijoz',
                  dataIndex: 'customer_name',
                  render: (v: string, r: CustomerPayment) => <Link to={`/customers/list/${r.customer}`}>{v}</Link>,
                },
              ]),
          { title: "To'lov usuli", dataIndex: 'payment_method_name' },
          { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} strong /> },
          {
            title: 'Taqsimlandi (cheklar)',
            dataIndex: 'allocations',
            render: (a: CustomerPayment['allocations']) =>
              a.length ? (
                <Space size={4} wrap>
                  {a.map((x, i) => (
                    <Tag key={x.sale_id ?? `balance-${i}`}>
                      {x.sale_id ? <Link to={`/sales/list/${x.sale_id}`}>{x.sale_number}</Link> : x.sale_number}:{' '}
                      {fmtMoney(x.amount)}
                    </Tag>
                  ))}
                </Space>
              ) : (
                <Tag>Avans</Tag>
              ),
          },
          { title: 'Smena', dataIndex: 'shift', render: (v) => (v ? `#${v}` : '—') },
          { title: 'Qabul qilgan', dataIndex: 'received_by_name' },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Izoh', dataIndex: 'note' },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) =>
              r.status === 'active' &&
              can('customer.manage') && (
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
          await api.post(`customer-payments/${cancelling!.id}/cancel/`, v)
          fb.message.success("To'lov bekor qilindi")
          await qc.invalidateQueries()
        }}
      >
        <Form.Item name="reason" label="Sabab" rules={[{ required: true, message: 'Sababni kiriting' }]}>
          <Input.TextArea rows={2} />
        </Form.Item>
      </FormModal>
    </>
  )
}

export default function CustomerPayments() {
  return (
    <Page title="Mijoz to'lovlari">
      <CustomerPaymentsTable />
    </Page>
  )
}
