import { PlusOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Select, Table } from 'antd'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { api } from '../../api/client'
import type { Category, Inventory } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { RefSelect } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb } from '../../lib/feedback'
import { fmtDateTime } from '../../lib/format'

export const INV_STATUS = [
  { value: 'draft', label: 'Qoralama' },
  { value: 'counting', label: 'Sanalmoqda' },
  { value: 'completed', label: 'Yakunlangan' },
  { value: 'cancelled', label: 'Bekor qilingan' },
]

export default function Inventories() {
  const t = useTable<Inventory>('inventories/')
  const navigate = useNavigate()
  const qc = useQueryClient()
  const { user, can } = useAuth()
  const showCost = can('stock.view_cost') // tannarx summalari ruxsatsiz javobda kelmaydi
  const [open, setOpen] = useState(false)

  return (
    <Page
      title="Inventarizatsiya"
      extra={
        <Button type="primary" icon={<PlusOutlined />} onClick={() => setOpen(true)}>
          Yangi inventarizatsiya
        </Button>
      }
    >
      <Toolbar>
        <Select allowClear placeholder="Holati" style={{ width: 180 }} options={INV_STATUS} onChange={(v) => t.setFilter('status', v)} />
      </Toolbar>
      <Table<Inventory>
        {...t.tableProps}
        onRow={(r) => ({ onDoubleClick: () => navigate(`/stock/inventories/${r.id}`) })}
        columns={[
          { title: 'Raqam', dataIndex: 'number', render: (v, r) => <Link to={`/stock/inventories/${r.id}`}>{v}</Link> },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Kategoriya', dataIndex: 'category_name', render: (v) => v ?? "To'liq" },
          { title: 'Javobgar', dataIndex: 'responsible_user_name' },
          { title: 'Qatorlar', dataIndex: 'items_count' },
          ...(showCost
            ? [
                { title: 'Kamomad', dataIndex: 'shortage_amount', align: 'right' as const, render: (v: string) => <Money value={v} colored /> },
                { title: 'Ortiqcha', dataIndex: 'surplus_amount', align: 'right' as const, render: (v: string) => <Money value={v} /> },
              ]
            : []),
          { title: 'Yakunlangan', dataIndex: 'completed_at', render: fmtDateTime },
        ]}
      />
      <FormModal
        open={open}
        title="Yangi inventarizatsiya"
        onClose={() => setOpen(false)}
        initialValues={{ responsible_user: user?.id }}
        onSubmit={async (v: Record<string, unknown>) => {
          const { data } = await api.post<Inventory>('inventories/', { ...v, category: v.category ?? null, note: v.note ?? '' })
          fb.message.success('Inventarizatsiya yaratildi')
          await qc.invalidateQueries()
          navigate(`/stock/inventories/${data.id}`)
        }}
      >
        <Form.Item name="category" label="Kategoriya" extra="Bo'sh qoldirilsa — barcha tovarlar bo'yicha to'liq inventarizatsiya">
          <RefSelect<Category> url="categories/" allowClear placeholder="To'liq" getLabel={(c) => c.name} />
        </Form.Item>
        <Form.Item name="responsible_user" label="Javobgar xodim" rules={[{ required: true }]}>
          <RefSelect<{ id: number; full_name: string }> url="users/cashiers/" getLabel={(u) => u.full_name} />
        </Form.Item>
        <Form.Item name="note" label="Izoh">
          <Input.TextArea rows={2} />
        </Form.Item>
      </FormModal>
    </Page>
  )
}
