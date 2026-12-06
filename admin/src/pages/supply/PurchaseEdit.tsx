import { CheckOutlined, DeleteOutlined, PlusOutlined, SaveOutlined, StopOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import {
  Alert,
  Button,
  Card,
  Col,
  DatePicker,
  Descriptions,
  Form,
  Input,
  Popconfirm,
  Row,
  Select,
  Spin,
  Table,
  Tag,
  Typography,
  type FormInstance,
} from 'antd'
import dayjs from 'dayjs'
import { useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { api } from '../../api/client'
import type { Product, ProductListItem, Purchase, Supplier } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, StatusTag } from '../../components/display'
import { MoneyInput, QtyInput, RemoteSelect } from '../../components/inputs'
import { Page } from '../../components/Page'
import { fb, showError } from '../../lib/feedback'
import { fmtDateTime, fmtMoney, fmtQty, num, toApiDate } from '../../lib/format'

/* eslint-disable @typescript-eslint/no-explicit-any */
const productDetail = (id: number) => ({
  queryKey: ['product-detail', id],
  queryFn: () => api.get<Product>(`products/${id}/`).then((r) => r.data),
  staleTime: 60_000,
})

function PackageSelect({ productId, ...rest }: { productId?: number; value?: number; onChange?: (v: number) => void; disabled?: boolean }) {
  const { data } = useQuery({ ...productDetail(productId ?? 0), enabled: !!productId })
  return (
    <Select
      style={{ width: 130 }}
      placeholder="Qadoq"
      options={(data?.packages ?? [])
        .filter((p) => p.is_active)
        .map((p) => ({ value: p.id!, label: p.is_base ? p.name : `${p.name} (×${fmtQty(p.ratio)})` }))}
      {...rest}
    />
  )
}

function ItemsTable({ form, readOnly }: { form: FormInstance; readOnly: boolean }) {
  const qc = useQueryClient()
  const items = (Form.useWatch('items', form) ?? []) as any[]

  const onProduct = async (idx: number, id?: number) => {
    if (!id) return
    try {
      const p = await qc.fetchQuery(productDetail(id))
      const base = p.packages.find((pk) => pk.is_base) ?? p.packages[0]
      const row = form.getFieldValue(['items', idx]) ?? {}
      form.setFieldValue(['items', idx], {
        ...row,
        product: id,
        product_name: p.name,
        package: base?.id,
        track_expiry: p.track_expiry,
        cost_price: row.cost_price ?? (p.last_cost_price && num(p.last_cost_price) > 0 ? String(Math.round(num(p.last_cost_price) * 100) / 100) : undefined),  // tannarx 4 xona, kirim narxi 2 xona
      })
    } catch (e) {
      showError(e)
    }
  }

  const total = items.reduce((s, i) => s + num(i?.quantity) * num(i?.cost_price), 0)

  return (
    <Form.List
      name="items"
      rules={[
        {
          validator: async (_, v) => {
            if (!v?.length) throw new Error('Kamida bitta qator kerak')
          },
        },
      ]}
    >
      {(fields, { add, remove }, { errors }) => (
        <>
          <Table
            size="small"
            pagination={false}
            rowKey="key"
            dataSource={fields}
            scroll={{ x: 'max-content' }}
            columns={[
              { title: '#', width: 36, render: (_, __, i) => i + 1 },
              {
                title: 'Tovar',
                render: (_, f) => (
                  <>
                    <Form.Item name={[f.name, 'product']} rules={[{ required: true, message: 'Tovarni tanlang' }]}>
                      <RemoteSelect<ProductListItem>
                        url="products/"
                        params={{ is_active: 'true' }}
                        placeholder="Nomi yoki shtrix-kod"
                        style={{ width: 260 }}
                        disabled={readOnly}
                        initialLabel={items[f.name]?.product_name}
                        getLabel={(p) => (
                          <span>
                            {p.name} {p.barcode && <Typography.Text type="secondary">· {p.barcode}</Typography.Text>}
                          </span>
                        )}
                        onChange={(v) => onProduct(f.name, v)}
                      />
                    </Form.Item>
                    {items[f.name]?.track_expiry && <Tag color="cyan">Muddat majburiy</Tag>}
                  </>
                ),
              },
              {
                title: 'Qadoq',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'package']} rules={[{ required: true, message: 'Qadoq' }]}>
                    <PackageSelect productId={items[f.name]?.product} disabled={readOnly} />
                  </Form.Item>
                ),
              },
              {
                title: 'Miqdor',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'quantity']} rules={[{ required: true, message: 'Miqdor' }]}>
                    <QtyInput min="0.001" style={{ width: 100 }} disabled={readOnly} />
                  </Form.Item>
                ),
              },
              {
                title: 'Tannarx (qadoq uchun)',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'cost_price']} rules={[{ required: true, message: 'Tannarx' }]}>
                    <MoneyInput style={{ width: 160 }} disabled={readOnly} />
                  </Form.Item>
                ),
              },
              {
                title: 'Summa',
                align: 'right',
                render: (_, f) => fmtMoney(num(items[f.name]?.quantity) * num(items[f.name]?.cost_price)),
              },
              {
                title: 'Partiya raqami',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'batch_number']}>
                    <Input style={{ width: 120 }} disabled={readOnly} placeholder="Avtomatik" />
                  </Form.Item>
                ),
              },
              {
                title: 'Yaroqlilik muddati',
                render: (_, f) => (
                  <Form.Item
                    name={[f.name, 'expiry_date']}
                    rules={[{ required: !!items[f.name]?.track_expiry, message: 'Muddat majburiy' }]}
                  >
                    <DatePicker format="DD.MM.YYYY" style={{ width: 140 }} disabled={readOnly} />
                  </Form.Item>
                ),
              },
              {
                title: 'Yangi chakana narx',
                render: (_, f) => (
                  <Form.Item
                    name={[f.name, 'new_retail_price']}
                    rules={[
                      {
                        validator: async (_, v) => {
                          if (v !== undefined && v !== null && v !== '' && Number(v) <= 0) throw new Error("Narx musbat bo'lishi kerak")
                        },
                      },
                    ]}
                  >
                    <MoneyInput style={{ width: 160 }} placeholder="ixtiyoriy" disabled={readOnly} />
                  </Form.Item>
                ),
              },
              {
                width: 40,
                render: (_, f) =>
                  !readOnly && <Button type="text" danger icon={<DeleteOutlined />} onClick={() => remove(f.name)} />,
              },
            ]}
            summary={() => (
              <Table.Summary.Row>
                <Table.Summary.Cell index={0} colSpan={5}>
                  <Typography.Text strong>Jami</Typography.Text>
                </Table.Summary.Cell>
                <Table.Summary.Cell index={1} align="right">
                  <Typography.Text strong>{fmtMoney(total)}</Typography.Text>
                </Table.Summary.Cell>
                <Table.Summary.Cell index={2} colSpan={4} />
              </Table.Summary.Row>
            )}
          />
          <Form.ErrorList errors={errors} />
          {!readOnly && (
            <Button type="dashed" icon={<PlusOutlined />} style={{ marginTop: 8 }} onClick={() => add({ quantity: '1' })}>
              Qator qo'shish
            </Button>
          )}
          {/* yashirin maydonlar */}
          {fields.map((f) => (
            <div key={f.key} hidden>
              <Form.Item name={[f.name, 'track_expiry']} noStyle>
                <Input />
              </Form.Item>
              <Form.Item name={[f.name, 'product_name']} noStyle>
                <Input />
              </Form.Item>
            </div>
          ))}
        </>
      )}
    </Form.List>
  )
}

const n = (v: unknown) => (v === null || v === undefined || v === '' ? undefined : String(Number(v)))

export default function PurchaseEdit() {
  const { id } = useParams()
  const isNew = !id
  const navigate = useNavigate()
  const qc = useQueryClient()
  const { can } = useAuth()
  const [form] = Form.useForm()
  const [busy, setBusy] = useState(false)

  const { data: purchase, isLoading } = useQuery({
    queryKey: ['purchases/', id],
    queryFn: () => api.get<Purchase>(`purchases/${id}/`).then((r) => r.data),
    enabled: !isNew,
  })
  const readOnly = !!purchase && purchase.status !== 'draft'

  useEffect(() => {
    if (!purchase) return
    form.setFieldsValue({
      supplier: purchase.supplier,
      invoice_number: purchase.invoice_number,
      invoice_date: purchase.invoice_date ? dayjs(purchase.invoice_date) : undefined,
      note: purchase.note,
      items: purchase.items.map((i) => ({
        product: i.product,
        product_name: i.product_name,
        package: i.package,
        track_expiry: i.track_expiry,
        quantity: n(i.quantity),
        cost_price: n(i.cost_price),
        batch_number: i.batch_number,
        expiry_date: i.expiry_date ? dayjs(i.expiry_date) : undefined,
        new_retail_price: n(i.new_retail_price),
      })),
    })
  }, [purchase, form])

  /** Saqlaydi va hujjat id'sini qaytaradi. */
  const save = async (): Promise<number | null> => {
    let v: any
    try {
      v = await form.validateFields()
    } catch {
      fb.message.warning("Formadagi xatolarni to'g'rilang")
      return null
    }
    const payload = {
      supplier: v.supplier,
      invoice_number: v.invoice_number ?? '',
      invoice_date: toApiDate(v.invoice_date) ?? null,
      note: v.note ?? '',
      items: (v.items ?? []).map((i: any) => ({
        product: i.product,
        package: i.package,
        quantity: i.quantity,
        cost_price: i.cost_price,
        batch_number: i.batch_number ?? '',
        expiry_date: toApiDate(i.expiry_date) ?? null,
        new_retail_price: i.new_retail_price || null,
      })),
    }
    try {
      const { data } = isNew ? await api.post<Purchase>('purchases/', payload) : await api.patch<Purchase>(`purchases/${id}/`, payload)
      await qc.invalidateQueries()
      return data.id
    } catch (e) {
      showError(e, form)
      return null
    }
  }

  const onSave = async () => {
    setBusy(true)
    const pid = await save()
    setBusy(false)
    if (pid) {
      fb.message.success('Qoralama saqlandi')
      if (isNew) navigate(`/supply/purchases/${pid}`, { replace: true })
    }
  }

  const onReceive = async () => {
    setBusy(true)
    try {
      const pid = await save()
      if (!pid) return
      await api.post(`purchases/${pid}/receive/`)
      fb.message.success('Kirim qabul qilindi — tovar omborga qo\'shildi')
      await qc.invalidateQueries()
      if (isNew) navigate(`/supply/purchases/${pid}`, { replace: true })
    } catch (e) {
      showError(e)
    } finally {
      setBusy(false)
    }
  }

  const onCancel = async () => {
    try {
      await api.post(`purchases/${id}/cancel/`)
      fb.message.success('Kirim bekor qilindi')
      await qc.invalidateQueries()
    } catch (e) {
      showError(e)
    }
  }

  if (!isNew && isLoading) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />

  return (
    <Page
      title={isNew ? 'Yangi kirim' : `Kirim ${purchase?.number ?? ''}`}
      back="/supply/purchases"
      card={false}
      extra={
        !readOnly && (
          <>
            {!isNew && (
              <Popconfirm title="Qoralama bekor qilinsinmi?" okText="Ha" cancelText="Yo'q" onConfirm={onCancel}>
                <Button danger icon={<StopOutlined />}>
                  Bekor qilish
                </Button>
              </Popconfirm>
            )}
            <Button icon={<SaveOutlined />} loading={busy} onClick={onSave}>
              Qoralamani saqlash
            </Button>
            {can('purchase.receive') && (
              <Popconfirm
                title="Kirimni qabul qilish"
                description="Har bir qatordan partiya yaratiladi va qoldiq oshadi. Keyin tahrirlab bo'lmaydi."
                okText="Qabul qilish"
                cancelText="Yo'q"
                onConfirm={onReceive}
              >
                <Button type="primary" icon={<CheckOutlined />} loading={busy}>
                  Saqlash va qabul qilish
                </Button>
              </Popconfirm>
            )}
          </>
        )
      }
    >
      {purchase && (
        <Card variant="borderless" style={{ marginBottom: 16 }}>
          <Descriptions size="small" column={{ xs: 1, md: 3 }}>
            <Descriptions.Item label="Holati">
              <StatusTag status={purchase.status} />
            </Descriptions.Item>
            <Descriptions.Item label="Summa">
              <Money value={purchase.total_amount} strong />
            </Descriptions.Item>
            <Descriptions.Item label="To'langan">
              <Money value={purchase.paid_amount} />
            </Descriptions.Item>
            <Descriptions.Item label="Yaratgan">
              {purchase.created_by_name}, {fmtDateTime(purchase.created_at)}
            </Descriptions.Item>
            <Descriptions.Item label="Qabul qilgan">
              {purchase.received_by_name ? `${purchase.received_by_name}, ${fmtDateTime(purchase.received_at)}` : '—'}
            </Descriptions.Item>
          </Descriptions>
        </Card>
      )}
      {readOnly && purchase?.status === 'received' && (
        <Alert
          type="info"
          showIcon
          style={{ marginBottom: 16 }}
          message="Kirim qabul qilingan. Xato bo'lsa — ta'minotchiga qaytarish hujjatini tuzing."
        />
      )}
      <Form form={form} layout="vertical" disabled={readOnly} initialValues={{ items: [{ quantity: '1' }] }}>
        <Card variant="borderless" style={{ marginBottom: 16 }}>
          <Row gutter={16}>
            <Col xs={24} md={8}>
              <Form.Item name="supplier" label="Ta'minotchi" rules={[{ required: true, message: "Ta'minotchini tanlang" }]}>
                <RemoteSelect<Supplier>
                  url="suppliers/"
                  params={{ is_active: 'true' }}
                  getLabel={(s) => s.name}
                  initialLabel={purchase?.supplier_name}
                  placeholder="Tanlang"
                  style={{ width: '100%' }}
                />
              </Form.Item>
            </Col>
            <Col xs={12} md={4}>
              <Form.Item name="invoice_number" label="Faktura raqami">
                <Input />
              </Form.Item>
            </Col>
            <Col xs={12} md={4}>
              <Form.Item name="invoice_date" label="Faktura sanasi">
                <DatePicker format="DD.MM.YYYY" style={{ width: '100%' }} />
              </Form.Item>
            </Col>
            <Col xs={24} md={8}>
              <Form.Item name="note" label="Izoh">
                <Input />
              </Form.Item>
            </Col>
          </Row>
        </Card>
        <Card variant="borderless" title="Tovarlar">
          <ItemsTable form={form} readOnly={readOnly} />
        </Card>
      </Form>
    </Page>
  )
}
