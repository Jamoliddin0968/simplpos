import { PlusOutlined, StopOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Col, DatePicker, Form, Input, Popconfirm, Row, Select, Table } from 'antd'
import dayjs from 'dayjs'
import { useState } from 'react'
import { api } from '../../api/client'
import type { Expense, ExpenseCategory } from '../../api/types'
import { Can } from '../../auth/AuthContext'
import { Money, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { DateRangeFilter, MoneyInput, RefSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { OpenShiftSelect, PaymentMethodSelect } from '../../components/shared'
import { useTable } from '../../hooks/useTable'
import { fb, run } from '../../lib/feedback'
import { fmtDate, fmtDateTime, toApiDate } from '../../lib/format'

/* eslint-disable @typescript-eslint/no-explicit-any */
export default function Expenses() {
  const t = useTable<Expense>('expenses/')
  const qc = useQueryClient()
  const [open, setOpen] = useState(false)
  return (
    <Page
      title="Xarajatlar"
      extra={
        <Can perm="expense.create">
          <Button type="primary" icon={<PlusOutlined />} onClick={() => setOpen(true)}>
            Xarajat yozish
          </Button>
        </Can>
      }
    >
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Tavsif" />
        <RefSelect<ExpenseCategory> url="expense-categories/" allowClear placeholder="Kategoriya" getLabel={(c) => c.name} onChange={(v) => t.setFilter('category', v)} />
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
        <DateRangeFilter onChange={(a, b) => t.setFilters({ expense_date__gte: a, expense_date__lte: b })} />
      </Toolbar>
      <Table<Expense>
        {...t.tableProps}
        columns={[
          { title: 'Sana', dataIndex: 'expense_date', render: fmtDate },
          { title: 'Kategoriya', dataIndex: 'category_name' },
          { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: "To'lov usuli", dataIndex: 'payment_method_name' },
          { title: 'Smena', dataIndex: 'shift', render: (v) => (v ? `#${v}` : '—') },
          { title: 'Tavsif', dataIndex: 'description' },
          { title: 'Yozgan', render: (_, r) => `${r.created_by_name}, ${fmtDateTime(r.created_at)}` },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) =>
              r.status === 'active' && (
                <Popconfirm
                  title="Xarajat bekor qilinsinmi?"
                  okText="Ha"
                  cancelText="Yo'q"
                  onConfirm={() =>
                    run(() => api.post(`expenses/${r.id}/cancel/`), 'Bekor qilindi').then((ok) => {
                      if (ok) void qc.invalidateQueries()
                    })
                  }
                >
                  <Button size="small" danger icon={<StopOutlined />}>
                    Bekor qilish
                  </Button>
                </Popconfirm>
              ),
          },
        ]}
      />
      <FormModal<any>
        open={open}
        title="Xarajat yozish"
        initialValues={{ expense_date: dayjs() }}
        onClose={() => setOpen(false)}
        onSubmit={async (v) => {
          await api.post('expenses/', {
            category: v.category,
            amount: v.amount,
            payment_method: v.payment_method,
            shift: v.shift ?? null,
            expense_date: toApiDate(v.expense_date),
            description: v.description ?? '',
          })
          fb.message.success('Xarajat yozildi')
          await qc.invalidateQueries()
        }}
      >
        <Row gutter={12}>
          <Col span={12}>
            <Form.Item name="category" label="Kategoriya" rules={[{ required: true }]}>
              <RefSelect<ExpenseCategory> url="expense-categories/" getLabel={(c) => c.name} filter={(c) => c.is_active} />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="amount" label="Summa" rules={[{ required: true }]}>
              <MoneyInput min="0.01" />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="payment_method" label="To'lov usuli" rules={[{ required: true }]}>
              <PaymentMethodSelect />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="expense_date" label="Sana" rules={[{ required: true }]}>
              <DatePicker format="DD.MM.YYYY" style={{ width: '100%' }} />
            </Form.Item>
          </Col>
        </Row>
        <Form.Item name="shift" label="Smena" extra="Kassadan naqd to'langan bo'lsa — ochiq smenani tanlang (smena naqdi kamayadi)">
          <OpenShiftSelect />
        </Form.Item>
        <Form.Item name="description" label="Tavsif">
          <Input.TextArea rows={2} />
        </Form.Item>
      </FormModal>
    </Page>
  )
}
