import { useQuery } from '@tanstack/react-query'
import { Col, Form, Input, Row, Select, Table, Typography, type SelectProps } from 'antd'
import { useState, type ReactNode } from 'react'
import { api } from '../api/client'
import type { PaymentMethod, Shift, Statement, StatementRow } from '../api/types'
import { useAuth } from '../auth/AuthContext'
import { useRefList } from '../hooks/useTable'
import { fmtDateTime, fmtMoney } from '../lib/format'
import { Money, StatCard } from './display'
import { FormModal } from './FormModal'
import { DateRangeFilter, MoneyInput } from './inputs'
import { Toolbar } from './Page'

/** Faol to'lov usullari. */
export function PaymentMethodSelect(props: Omit<SelectProps, 'options'>) {
  const { data } = useRefList<PaymentMethod>('payment-methods/')
  return (
    <Select
      placeholder="To'lov usuli"
      options={(data ?? []).filter((m) => m.is_active).map((m) => ({ value: m.id, label: m.name }))}
      {...props}
    />
  )
}

/** Ochiq smenalar (naqd to'lovni smenaga bog'lash uchun). */
export function OpenShiftSelect(props: Omit<SelectProps, 'options'>) {
  const { can } = useAuth()
  const { data, isFetching } = useRefList<Shift>('shifts/', { status: 'open' }, can('report.cashier'))
  return (
    <Select
      allowClear
      loading={isFetching}
      placeholder="Smena (ixtiyoriy)"
      options={(data ?? []).map((s) => ({
        value: s.id,
        label: `#${s.id} · ${s.cash_register_name}${s.active_cashier ? ` · ${s.active_cashier.name}` : ''}`,
      }))}
      notFoundContent="Ochiq smena yo'q"
      {...props}
    />
  )
}

export interface PayValues {
  payment_method: number
  amount: string
  shift?: number | null
  purchase?: number | null
  note?: string
}

/** Qarz to'lovi / ta'minotchiga to'lov modali. */
export function PaymentModal({
  open,
  title,
  onClose,
  onSubmit,
  debt,
  extraFields,
}: {
  open: boolean
  title: string
  onClose: () => void
  onSubmit: (v: PayValues) => Promise<unknown>
  debt?: unknown
  extraFields?: ReactNode
}) {
  return (
    <FormModal<PayValues> open={open} title={title} onClose={onClose} onSubmit={onSubmit}>
      {debt !== undefined && (
        <Typography.Paragraph>
          Joriy qarz: <Money value={debt} strong colored />
        </Typography.Paragraph>
      )}
      <Row gutter={12}>
        <Col span={12}>
          <Form.Item name="payment_method" label="To'lov usuli" rules={[{ required: true }]}>
            <PaymentMethodSelect />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="amount" label="Summa" rules={[{ required: true, message: 'Summani kiriting' }]}>
            <MoneyInput min="0.01" autoFocus />
          </Form.Item>
        </Col>
      </Row>
      {extraFields}
      <Form.Item name="shift" label="Smena" extra="Naqd pul kassadan berilsa/olinsa, o'zingiz ochgan smenani tanlang (boshqa kassir smenasi qabul qilinmaydi)">
        <OpenShiftSelect />
      </Form.Item>
      <Form.Item name="note" label="Izoh">
        <Input />
      </Form.Item>
    </FormModal>
  )
}

/** Akt-sverka (mijoz yoki ta'minotchi). */
export function StatementView({ url, typeLabels }: { url: string; typeLabels: Record<string, string> }) {
  const [range, setRange] = useState<{ date_from?: string; date_to?: string }>({})
  const { data, isFetching } = useQuery({
    queryKey: [url, range],
    queryFn: () => api.get<Statement>(url, { params: range }).then((r) => r.data),
  })
  return (
    <>
      <Toolbar>
        <DateRangeFilter onChange={(date_from, date_to) => setRange({ date_from, date_to })} />
      </Toolbar>
      <Row gutter={[12, 12]} style={{ marginBottom: 12 }}>
        <Col xs={12} md={6}>
          <StatCard title="Boshlang'ich qoldiq" value={data?.opening_balance} money />
        </Col>
        <Col xs={12} md={6}>
          <StatCard title="Debet (qarz oshdi)" value={data?.debit} money color="#cf1322" />
        </Col>
        <Col xs={12} md={6}>
          <StatCard title="Kredit (qarz kamaydi)" value={data?.credit} money color="#389e0d" />
        </Col>
        <Col xs={12} md={6}>
          <StatCard title="Yakuniy qoldiq" value={data?.closing_balance} money />
        </Col>
      </Row>
      <Table<StatementRow>
        rowKey="id"
        size="small"
        loading={isFetching}
        dataSource={data?.rows ?? []}
        pagination={{ pageSize: 50, hideOnSinglePage: true }}
        scroll={{ x: 'max-content' }}
        columns={[
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Turi', dataIndex: 'type', render: (v) => typeLabels[v] ?? v },
          { title: 'Hujjat', render: (_, r) => (r.document_type ? `${r.document_type} #${r.document_id}` : '—') },
          {
            title: 'Debet',
            align: 'right',
            render: (_, r) => (Number(r.amount) > 0 ? fmtMoney(r.amount) : ''),
          },
          {
            title: 'Kredit',
            align: 'right',
            render: (_, r) => (Number(r.amount) < 0 ? fmtMoney(-Number(r.amount)) : ''),
          },
          { title: 'Qoldiq', dataIndex: 'balance_after', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Izoh', dataIndex: 'note' },
        ]}
      />
    </>
  )
}
