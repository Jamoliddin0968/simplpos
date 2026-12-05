import { RollbackOutlined, StopOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Alert, Button, Card, Col, Descriptions, Form, Input, InputNumber, Row, Select, Spin, Table, Tag, Typography } from 'antd'
import { useState } from 'react'
import { Link, useParams } from 'react-router-dom'
import { api } from '../../api/client'
import type { Sale, SaleItem } from '../../api/types'
import { Can, useAuth } from '../../auth/AuthContext'
import { Money, Qty, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { Page } from '../../components/Page'
import { OpenShiftSelect, PaymentMethodSelect } from '../../components/shared'
import { fb } from '../../lib/feedback'
import { fmtDate, fmtDateTime, fmtMoney, num } from '../../lib/format'

/* eslint-disable @typescript-eslint/no-explicit-any */
function ReturnItems({ sale }: { sale: Sale }) {
  const form = Form.useFormInstance()
  const values = (Form.useWatch('qty', form) ?? {}) as Record<string, string | null>
  const estimate = sale.items.reduce((s, i) => s + (num(values[i.id]) * num(i.net_total)) / (num(i.quantity) || 1), 0)
  return (
    <>
      <Table<SaleItem>
        size="small"
        rowKey="id"
        pagination={false}
        dataSource={sale.items}
        columns={[
          { title: 'Tovar', render: (_, i) => `${i.product_name} (${i.package_name})` },
          { title: 'Sotilgan', dataIndex: 'quantity', align: 'right', render: (v) => <Qty value={v} /> },
          { title: 'Qaytarilgan', dataIndex: 'returned_quantity', align: 'right', render: (v) => <Qty value={v} /> },
          {
            title: 'Qaytarish miqdori',
            render: (_, i) => {
              const max = num(i.quantity) - num(i.returned_quantity)
              return (
                <Form.Item name={['qty', String(i.id)]} noStyle>
                  <InputNumber<string> stringMode min="0" max={String(max)} disabled={max <= 0} style={{ width: 110 }} placeholder={`≤ ${max}`} />
                </Form.Item>
              )
            },
          },
          {
            title: 'Markirovka kodlari',
            render: (_, i) =>
              i.markings.length > 0 ? (
                <Form.Item name={['markings', String(i.id)]} noStyle>
                  <Select mode="multiple" style={{ minWidth: 200 }} options={i.markings.map((m) => ({ value: m, label: m }))} placeholder="Kodlarni tanlang" />
                </Form.Item>
              ) : (
                '—'
              ),
          },
        ]}
      />
      <Typography.Paragraph style={{ marginTop: 8 }}>
        Taxminiy qaytarish summasi: <b>{fmtMoney(estimate)}</b>
        {num(sale.debt_remaining) > 0 && (
          <Typography.Text type="secondary"> — avval chekning qolgan qarzidan ({fmtMoney(sale.debt_remaining)}) ayriladi</Typography.Text>
        )}
      </Typography.Paragraph>
    </>
  )
}

export default function SaleDetail() {
  const { id } = useParams()
  const qc = useQueryClient()
  const { can } = useAuth()
  const [modal, setModal] = useState<'cancel' | 'return' | null>(null)
  const { data: s, isLoading } = useQuery({
    queryKey: ['sales/', id],
    queryFn: () => api.get<Sale>(`sales/${id}/`).then((r) => r.data),
  })
  if (isLoading || !s) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />
  const done = s.status === 'completed'
  const returnable = done || s.status === 'partially_returned'
  const canReturnAny = returnable && s.items.some((i) => num(i.quantity) > num(i.returned_quantity))

  return (
    <Page
      title={`Chek ${s.number}`}
      back="/sales/list"
      card={false}
      extra={
        <>
          {returnable && (
            <Can perm="sale.return">
              <Button icon={<RollbackOutlined />} disabled={!canReturnAny} onClick={() => setModal('return')}>
                Qaytarish
              </Button>
            </Can>
          )}
          {done && (
            <Can perm="sale.cancel">
              <Button danger icon={<StopOutlined />} onClick={() => setModal('cancel')}>
                Bekor qilish
              </Button>
            </Can>
          )}
        </>
      }
    >
      {s.status === 'cancelled' && (
        <Alert
          type="error"
          showIcon
          style={{ marginBottom: 16 }}
          message={`Chek bekor qilingan: ${s.cancelled_by_name ?? ''}, ${fmtDateTime(s.cancelled_at)}`}
          description={s.cancel_reason}
        />
      )}
      <Row gutter={[16, 16]}>
        <Col xs={24} lg={16}>
          <Card variant="borderless" title="Tovarlar" style={{ marginBottom: 16 }}>
            <Table<SaleItem>
              size="small"
              rowKey="id"
              pagination={false}
              dataSource={s.items}
              scroll={{ x: 'max-content' }}
              columns={[
                {
                  title: 'Tovar',
                  render: (_, i) => (
                    <>
                      <Link to={`/catalog/products/${i.product}`}>{i.product_name}</Link>
                      {i.promotion_name && <Tag color="magenta" style={{ marginLeft: 6 }}>{i.promotion_name}</Tag>}
                    </>
                  ),
                },
                { title: 'Qadoq', dataIndex: 'package_name' },
                { title: 'Miqdor', dataIndex: 'quantity', align: 'right', render: (v) => <Qty value={v} /> },
                { title: 'Narx', dataIndex: 'unit_price', align: 'right', render: (v) => <Money value={v} /> },
                { title: 'Chegirma', dataIndex: 'discount_amount', align: 'right', render: (v) => (num(v) ? <Money value={v} /> : '—') },
                { title: 'Summa', dataIndex: 'net_total', align: 'right', render: (v) => <Money value={v} strong /> },
                ...(can('stock.view_cost')
                  ? [{ title: 'Tannarx', dataIndex: 'cost_amount', align: 'right' as const, render: (v: string) => <Money value={v} /> }]
                  : []),
                { title: 'QQS', render: (_, i) => (num(i.vat_percent) ? `${num(i.vat_percent)}% · ${fmtMoney(i.vat_amount)}` : '—') },
                {
                  title: 'Qaytarilgan',
                  dataIndex: 'returned_quantity',
                  align: 'right',
                  render: (v) => (num(v) ? <Tag color="orange"><Qty value={v} /></Tag> : '—'),
                },
              ]}
            />
          </Card>
          {s.returns.length > 0 && (
            <Card variant="borderless" title="Qaytarishlar">
              <Table
                size="small"
                rowKey="id"
                pagination={false}
                dataSource={s.returns}
                columns={[
                  { title: 'Raqam', dataIndex: 'number' },
                  { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
                  { title: 'Summa', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} /> },
                ]}
              />
            </Card>
          )}
        </Col>
        <Col xs={24} lg={8}>
          <Card variant="borderless" style={{ marginBottom: 16 }}>
            <Descriptions column={1} size="small">
              <Descriptions.Item label="Holati">
                <StatusTag status={s.status} />
              </Descriptions.Item>
              <Descriptions.Item label="Sana">{fmtDateTime(s.created_at)}</Descriptions.Item>
              <Descriptions.Item label="Kassa / smena">
                {s.cash_register_name} · #{s.shift}
              </Descriptions.Item>
              <Descriptions.Item label="Kassir">{s.cashier_name}</Descriptions.Item>
              <Descriptions.Item label="Mijoz">
                {s.customer ? <Link to={`/customers/list/${s.customer}`}>{s.customer_name}</Link> : '—'}
              </Descriptions.Item>
              <Descriptions.Item label="Narx turi">{s.price_type_name}</Descriptions.Item>
              {s.note && <Descriptions.Item label="Izoh">{s.note}</Descriptions.Item>}
            </Descriptions>
          </Card>
          <Card variant="borderless" title="Hisob" style={{ marginBottom: 16 }}>
            <Descriptions column={1} size="small">
              <Descriptions.Item label="Oraliq summa">{fmtMoney(s.subtotal)}</Descriptions.Item>
              <Descriptions.Item label="Qator chegirmalari">{fmtMoney(s.items_discount)}</Descriptions.Item>
              <Descriptions.Item label="Chek chegirmasi">
                {fmtMoney(s.receipt_discount)} {s.receipt_promotion_name && <Tag color="magenta">{s.receipt_promotion_name}</Tag>}
              </Descriptions.Item>
              {s.discount_approved_by_name && <Descriptions.Item label="Chegirmani tasdiqlagan">{s.discount_approved_by_name}</Descriptions.Item>}
              <Descriptions.Item label="Jami">
                <Money value={s.total_amount} strong />
              </Descriptions.Item>
              <Descriptions.Item label="QQS">{fmtMoney(s.vat_amount)}</Descriptions.Item>
              <Descriptions.Item label="To'langan">{fmtMoney(s.paid_amount)}</Descriptions.Item>
              <Descriptions.Item label="Nasiya">{fmtMoney(s.debt_amount)}</Descriptions.Item>
              {num(s.debt_amount) > 0 && (
                <>
                  <Descriptions.Item label="Nasiya to'langan">{fmtMoney(s.debt_paid_amount)}</Descriptions.Item>
                  <Descriptions.Item label="Qarz qoldig'i">
                    <Money value={s.debt_remaining} colored strong />
                  </Descriptions.Item>
                  <Descriptions.Item label="To'lov muddati">{fmtDate(s.debt_due_date)}</Descriptions.Item>
                </>
              )}
            </Descriptions>
          </Card>
          <Card variant="borderless" title="To'lovlar">
            <Table
              size="small"
              rowKey="id"
              pagination={false}
              dataSource={s.payments}
              columns={[
                { title: 'Usul', dataIndex: 'payment_method_name' },
                { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} /> },
                {
                  title: 'Qo\'shimcha',
                  render: (_, p) =>
                    p.transaction_ref
                      ? `Tranz.: ${p.transaction_ref}`
                      : num(p.change_amount)
                        ? `Olingan ${fmtMoney(p.received_amount)}, qaytim ${fmtMoney(p.change_amount)}`
                        : '',
                },
              ]}
            />
          </Card>
        </Col>
      </Row>

      <FormModal<{ reason: string }>
        open={modal === 'cancel'}
        title={`Chekni bekor qilish: ${s.number}`}
        okText="Chekni bekor qilish"
        okDanger
        onClose={() => setModal(null)}
        onSubmit={async (v) => {
          await api.post(`sales/${s.id}/cancel/`, v)
          fb.message.success('Chek bekor qilindi')
          await qc.invalidateQueries()
        }}
      >
        <Alert
          type="warning"
          showIcon
          style={{ marginBottom: 12 }}
          message="Bekor qilish faqat chek sotilgan smena ochiq bo'lsa, qaytarish va nasiya to'lovi bo'lmagan bo'lsa mumkin."
        />
        <Form.Item name="reason" label="Sabab" rules={[{ required: true, message: 'Sababni kiriting' }]}>
          <Input.TextArea rows={2} />
        </Form.Item>
      </FormModal>

      <FormModal<any>
        open={modal === 'return'}
        title={`Qaytarish: chek ${s.number}`}
        width={860}
        okText="Qaytarishni rasmiylashtirish"
        onClose={() => setModal(null)}
        onSubmit={async (v) => {
          const items = s.items
            .map((i) => ({
              sale_item_id: i.id,
              quantity: v.qty?.[String(i.id)],
              marking_codes: v.markings?.[String(i.id)] ?? undefined,
            }))
            .filter((i) => num(i.quantity) > 0)
          if (!items.length) throw new Error('Qaytariladigan miqdorni kiriting.')
          await api.post(`sales/${s.id}/return/`, {
            shift_id: v.shift_id,
            refund_method_id: v.refund_method_id ?? null,
            reason: v.reason,
            items,
          })
          fb.message.success('Qaytarish rasmiylashtirildi')
          await qc.invalidateQueries()
        }}
      >
        <Row gutter={12}>
          <Col xs={24} md={8}>
            <Form.Item name="shift_id" label="Smena (ochiq)" rules={[{ required: true, message: 'Ochiq smenani tanlang' }]}>
              {can('report.cashier') ? <OpenShiftSelect allowClear={false} placeholder="Ochiq smena" /> : <InputNumber min={1} style={{ width: '100%' }} placeholder="Smena ID" />}
            </Form.Item>
          </Col>
          <Col xs={24} md={8}>
            <Form.Item name="refund_method_id" label="Pulni qaytarish usuli" extra="Nasiya chekida avval qarz kamayadi">
              <PaymentMethodSelect allowClear />
            </Form.Item>
          </Col>
          <Col xs={24} md={8}>
            <Form.Item name="reason" label="Sabab" rules={[{ required: true, message: 'Sabab majburiy' }]}>
              <Input />
            </Form.Item>
          </Col>
        </Row>
        <ReturnItems sale={s} />
      </FormModal>
    </Page>
  )
}
