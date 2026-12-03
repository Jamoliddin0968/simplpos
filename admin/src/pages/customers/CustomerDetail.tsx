import { DollarOutlined, EditOutlined, SwapOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Button, Card, Col, Descriptions, Form, Input, Row, Spin, Switch, Table, Tabs, Tag } from 'antd'
import dayjs from 'dayjs'
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { api } from '../../api/client'
import type { Customer, SaleListItem } from '../../api/types'
import { Can, useAuth } from '../../auth/AuthContext'
import { ActiveTag, CUSTOMER_TX_TYPE, Money, StatCard } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { MoneyInput } from '../../components/inputs'
import { Page } from '../../components/Page'
import { PaymentModal, StatementView } from '../../components/shared'
import { fb } from '../../lib/feedback'
import { fmtDate, fmtDateTime, num } from '../../lib/format'
import { CustomerFormFields, customerFromForm, customerToForm } from './customerForm'
import { CustomerPaymentsTable } from './CustomerPayments'
import { SalesTable } from '../sales/Sales'

function DebtsTab({ customerId }: { customerId: number }) {
  const { data, isFetching } = useQuery({
    queryKey: ['customers/', customerId, 'debts'],
    queryFn: () => api.get<SaleListItem[]>(`customers/${customerId}/debts/`).then((r) => r.data),
  })
  return (
    <Table<SaleListItem>
      rowKey="id"
      size="small"
      loading={isFetching}
      dataSource={data ?? []}
      pagination={false}
      scroll={{ x: 'max-content' }}
      columns={[
        { title: 'Chek', dataIndex: 'number', render: (v, r) => <Link to={`/sales/list/${r.id}`}>{v}</Link> },
        { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
        { title: 'Chek summasi', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} /> },
        { title: 'Nasiya', dataIndex: 'debt_amount', align: 'right', render: (v) => <Money value={v} /> },
        { title: "To'langan", dataIndex: 'debt_paid_amount', align: 'right', render: (v) => <Money value={v} /> },
        { title: 'Qolgan', dataIndex: 'debt_remaining', align: 'right', render: (v) => <Money value={v} strong colored /> },
        {
          title: 'Muddat',
          dataIndex: 'debt_due_date',
          render: (v) =>
            v ? <Tag color={dayjs(v).isBefore(dayjs(), 'day') ? 'red' : 'blue'}>{fmtDate(v)}</Tag> : '—',
        },
        { title: 'Kassir', dataIndex: 'cashier_name' },
      ]}
    />
  )
}

export default function CustomerDetail() {
  const { id } = useParams()
  const cid = Number(id)
  const qc = useQueryClient()
  const { can } = useAuth()
  const [modal, setModal] = useState<'edit' | 'pay' | 'adjust' | null>(null)
  const { data: c, isLoading } = useQuery({
    queryKey: ['customers/', cid],
    queryFn: () => api.get<Customer>(`customers/${cid}/`).then((r) => r.data),
  })
  if (isLoading || !c) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />

  const tabs = [
    { key: 'debts', label: 'Ochiq qarzlar', children: <DebtsTab customerId={cid} /> },
    ...(can('customer.payment') ? [{ key: 'payments', label: "To'lovlar", children: <CustomerPaymentsTable customerId={cid} /> }] : []),
    { key: 'sales', label: 'Xaridlar', children: <SalesTable fixedFilters={{ customer: cid }} /> },
    ...(can('customer.manage')
      ? [{ key: 'statement', label: 'Akt-sverka', children: <StatementView url={`customers/${cid}/statement/`} typeLabels={CUSTOMER_TX_TYPE} /> }]
      : []),
  ]

  return (
    <Page
      title={c.full_name}
      back="/customers/list"
      card={false}
      extra={
        <>
          <Can perm="customer.manage">
            <Button icon={<SwapOutlined />} onClick={() => setModal('adjust')}>
              Balansni tuzatish
            </Button>
            <Button icon={<EditOutlined />} onClick={() => setModal('edit')}>
              Tahrirlash
            </Button>
          </Can>
          <Can perm="customer.payment">
            <Button type="primary" icon={<DollarOutlined />} onClick={() => setModal('pay')}>
              Qarz to'lovi
            </Button>
          </Can>
        </>
      }
    >
      <Row gutter={[16, 16]} style={{ marginBottom: 16 }}>
        <Col xs={24} lg={12}>
          <Card variant="borderless" style={{ height: '100%' }}>
            <Descriptions column={{ xs: 1, md: 2 }} size="small">
              <Descriptions.Item label="Telefon">{c.phone}</Descriptions.Item>
              <Descriptions.Item label="Qo'shimcha">{c.extra_phone || '—'}</Descriptions.Item>
              <Descriptions.Item label="Manzil">{c.address || '—'}</Descriptions.Item>
              <Descriptions.Item label="Narx turi">{c.price_type_name ?? 'Standart'}</Descriptions.Item>
              <Descriptions.Item label="Nasiya muddati">{c.default_debt_days ? `${c.default_debt_days} kun` : '—'}</Descriptions.Item>
              <Descriptions.Item label="Telegram">{c.telegram_chat_id || '—'}</Descriptions.Item>
              <Descriptions.Item label="SMS">{c.sms_enabled ? 'Yoqilgan' : "O'chirilgan"}</Descriptions.Item>
              <Descriptions.Item label="Holati">
                <ActiveTag active={c.is_active} />
              </Descriptions.Item>
              {c.note && <Descriptions.Item label="Izoh">{c.note}</Descriptions.Item>}
            </Descriptions>
          </Card>
        </Col>
        <Col xs={12} lg={4}>
          <StatCard title="Qarz" value={c.debt_balance} money color={num(c.debt_balance) > 0 ? '#cf1322' : '#389e0d'} />
        </Col>
        <Col xs={12} lg={4}>
          <StatCard title="Muddati o'tgan" value={c.overdue_amount ?? 0} money color={num(c.overdue_amount) > 0 ? '#cf1322' : undefined} />
        </Col>
        <Col xs={24} lg={4}>
          <StatCard
            title="Qarz limiti"
            value={c.debt_limit ?? 0}
            money={c.debt_limit !== null}
            suffix={c.debt_limit === null ? 'cheklovsiz' : undefined}
            extra={c.nearest_due_date && <Tag>Eng yaqin muddat: {fmtDate(c.nearest_due_date)}</Tag>}
          />
        </Col>
      </Row>
      <Card variant="borderless">
        <Tabs items={tabs} destroyOnHidden />
      </Card>

      <FormModal
        open={modal === 'edit'}
        title="Mijozni tahrirlash"
        width={640}
        initialValues={customerToForm(c)}
        onClose={() => setModal(null)}
        onSubmit={async (v) => {
          await api.patch(`customers/${cid}/`, customerFromForm(v))
          fb.message.success('Saqlandi')
          await qc.invalidateQueries()
        }}
      >
        <CustomerFormFields />
      </FormModal>
      <PaymentModal
        open={modal === 'pay'}
        title={`Qarz to'lovi: ${c.full_name}`}
        debt={c.debt_balance}
        onClose={() => setModal(null)}
        onSubmit={async (v) => {
          await api.post(`customers/${cid}/pay/`, { ...v, shift: v.shift ?? null, note: v.note ?? '' })
          fb.message.success("To'lov qabul qilindi va eng eski qarzlarga taqsimlandi")
          await qc.invalidateQueries()
        }}
      />
      <FormModal<{ amount: string; note: string; opening: boolean }>
        open={modal === 'adjust'}
        title="Balansni tuzatish"
        initialValues={{ opening: false }}
        onClose={() => setModal(null)}
        onSubmit={async (v) => {
          await api.post(`customers/${cid}/adjust/`, { ...v, opening: !!v.opening })
          fb.message.success('Balans tuzatildi')
          await qc.invalidateQueries()
        }}
      >
        <Form.Item name="amount" label="Summa (+ qarz oshadi, − kamayadi)" rules={[{ required: true }]}>
          <MoneyInput min={undefined} />
        </Form.Item>
        <Form.Item name="note" label="Izoh" rules={[{ required: true, message: 'Izoh majburiy' }]}>
          <Input />
        </Form.Item>
        <Form.Item name="opening" label="Boshlang'ich qoldiq" valuePropName="checked">
          <Switch />
        </Form.Item>
      </FormModal>
    </Page>
  )
}
