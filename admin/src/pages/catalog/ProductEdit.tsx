import { DeleteOutlined, HistoryOutlined, PlusOutlined, SaveOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import {
  Alert,
  Button,
  Card,
  Col,
  Descriptions,
  Form,
  Input,
  InputNumber,
  Radio,
  Row,
  Select,
  Space,
  Spin,
  Switch,
  Table,
  Tag,
  Tooltip,
  Typography,
} from 'antd'
import { useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { api } from '../../api/client'
import type { Category, PriceType, Product, ProductPackage, Unit } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, Qty } from '../../components/display'
import { MoneyInput, QtyInput, RefSelect } from '../../components/inputs'
import { Page } from '../../components/Page'
import { useRefList } from '../../hooks/useTable'
import { fb, showError } from '../../lib/feedback'
import { fmtDateTime } from '../../lib/format'
import { PriceHistoryDrawer } from './PriceHistoryDrawer'

/* eslint-disable @typescript-eslint/no-explicit-any */
const n = (v: unknown) => (v === null || v === undefined || v === '' ? v : String(Number(v)))

function toForm(p: Product) {
  return {
    ...p,
    min_stock: n(p.min_stock),
    vat_percent: n(p.vat_percent),
    packages: p.packages.map((pk) => ({
      ...pk,
      ratio: n(pk.ratio),
      prices: pk.prices.map((pr) => ({ price_type: pr.price_type, min_quantity: n(pr.min_quantity), price: n(pr.price) })),
    })),
  }
}

function fromForm(v: any) {
  return {
    name: v.name,
    sku: v.sku || null,
    category: v.category ?? null,
    unit: v.unit,
    is_weighted: !!v.is_weighted,
    plu_code: v.is_weighted ? v.plu_code || null : v.plu_code || null,
    track_expiry: !!v.track_expiry,
    requires_marking: !!v.requires_marking,
    ikpu_code: v.ikpu_code ?? '',
    vat_percent: v.vat_percent ?? '0',
    min_stock: v.min_stock ?? '0',
    description: v.description ?? '',
    is_active: v.is_active ?? true,
    packages: (v.packages ?? []).map((pk: any) => ({
      ...(pk.id ? { id: pk.id } : {}),
      name: pk.name,
      ratio: pk.is_base ? '1' : pk.ratio,
      is_base: !!pk.is_base,
      ikpu_package_code: pk.ikpu_package_code ?? '',
      is_active: pk.is_active ?? true,
      barcodes: (pk.barcodes ?? []).map((b: string) => b.trim()).filter(Boolean),
      prices: (pk.prices ?? [])
        .filter((pr: any) => pr && pr.price_type && pr.price !== undefined && pr.price !== null && pr.price !== '')
        .map((pr: any) => ({ price_type: pr.price_type, min_quantity: pr.min_quantity || '1', price: pr.price })),
    })),
  }
}

function PricesEditor({ pkgIndex, disabled }: { pkgIndex: number; disabled: boolean }) {
  const { data: priceTypes } = useRefList<PriceType>('price-types/')
  const defaultType = priceTypes?.find((p) => p.is_default)?.id
  return (
    <Form.List name={[pkgIndex, 'prices']}>
      {(fields, { add, remove }) => (
        <>
          <Table
            size="small"
            pagination={false}
            dataSource={fields}
            rowKey="key"
            locale={{ emptyText: "Narx kiritilmagan" }}
            columns={[
              {
                title: 'Narx turi',
                width: 180,
                render: (_, f) => (
                  <Form.Item name={[f.name, 'price_type']} rules={[{ required: true, message: 'Tanlang' }]}>
                    <Select
                      disabled={disabled}
                      options={(priceTypes ?? []).map((p) => ({ value: p.id, label: p.name }))}
                      placeholder="Narx turi"
                    />
                  </Form.Item>
                ),
              },
              {
                title: (
                  <Tooltip title="Miqdor pog'onasi: shu miqdordan boshlab bu narx qo'llanadi">
                    Min. miqdor
                  </Tooltip>
                ),
                width: 130,
                render: (_, f) => (
                  <Form.Item name={[f.name, 'min_quantity']} rules={[{ required: true, message: 'Kiriting' }]}>
                    <QtyInput disabled={disabled} min="0.001" />
                  </Form.Item>
                ),
              },
              {
                title: 'Narx',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'price']} rules={[{ required: true, message: 'Narxni kiriting' }]}>
                    <MoneyInput disabled={disabled} />
                  </Form.Item>
                ),
              },
              {
                width: 40,
                render: (_, f) => <Button size="small" danger type="text" icon={<DeleteOutlined />} disabled={disabled} onClick={() => remove(f.name)} />,
              },
            ]}
          />
          <Button
            size="small"
            type="dashed"
            icon={<PlusOutlined />}
            style={{ marginTop: 8 }}
            disabled={disabled}
            onClick={() => add({ price_type: defaultType, min_quantity: '1', price: undefined })}
          >
            Narx qo'shish
          </Button>
        </>
      )}
    </Form.List>
  )
}

export default function ProductEdit() {
  const { id } = useParams()
  const isNew = !id
  const navigate = useNavigate()
  const qc = useQueryClient()
  const { can } = useAuth()
  const [form] = Form.useForm()
  const [saving, setSaving] = useState(false)
  const [history, setHistory] = useState(false)
  const canEdit = can('product.manage')
  const priceLocked = !isNew && !can('price.change')
  const { data: units } = useRefList<Unit>('units/')
  const { data: priceTypes } = useRefList<PriceType>('price-types/')

  const { data: product, isLoading } = useQuery({
    queryKey: ['products/', id],
    queryFn: () => api.get<Product>(`products/${id}/`).then((r) => r.data),
    enabled: !isNew,
  })

  useEffect(() => {
    if (product) form.setFieldsValue(toForm(product))
  }, [product, form])

  // yangi tovar uchun boshlang'ich qadoq
  useEffect(() => {
    if (isNew && units?.length && priceTypes && !form.getFieldValue('unit')) {
      const unit = units[0]
      form.setFieldsValue({
        unit: unit.id,
        packages: [
          {
            name: unit.short_name,
            ratio: '1',
            is_base: true,
            is_active: true,
            barcodes: [],
            prices: [{ price_type: priceTypes.find((p) => p.is_default)?.id, min_quantity: '1', price: undefined }],
          },
        ],
      })
    }
  }, [isNew, units, priceTypes, form])

  const isWeighted = Form.useWatch('is_weighted', form)
  const packages: ProductPackage[] | undefined = Form.useWatch('packages', form)

  const setBase = (idx: number) => {
    const pk = (form.getFieldValue('packages') ?? []) as any[]
    form.setFieldValue(
      'packages',
      pk.map((p, i) => ({ ...p, is_base: i === idx, ratio: i === idx ? '1' : p.ratio })),
    )
  }

  const save = async () => {
    let values: any
    try {
      values = await form.validateFields()
    } catch {
      fb.message.warning("Formadagi xatolarni to'g'rilang")
      return
    }
    const payload = fromForm(values)
    const bases = payload.packages.filter((p: any) => p.is_base)
    if (bases.length !== 1) {
      fb.message.error("Aynan bitta asosiy qadoq bo'lishi kerak.")
      return
    }
    setSaving(true)
    try {
      if (isNew) {
        const { data } = await api.post<Product>('products/', payload)
        fb.message.success('Tovar yaratildi')
        await qc.invalidateQueries()
        navigate(`/catalog/products/${data.id}`, { replace: true })
      } else {
        const { data } = await api.patch<Product>(`products/${id}/`, payload)
        fb.message.success('Saqlandi')
        form.setFieldsValue(toForm(data))
        await qc.invalidateQueries()
      }
    } catch (e) {
      showError(e, form)
    } finally {
      setSaving(false)
    }
  }

  if (!isNew && isLoading) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />

  return (
    <Page
      title={isNew ? 'Yangi tovar' : product?.name}
      back="/catalog/products"
      card={false}
      extra={
        <>
          {!isNew && (
            <Button icon={<HistoryOutlined />} onClick={() => setHistory(true)}>
              Narx tarixi
            </Button>
          )}
          {canEdit && (
            <Button type="primary" icon={<SaveOutlined />} loading={saving} onClick={save}>
              Saqlash
            </Button>
          )}
        </>
      }
    >
      {!canEdit && <Alert type="info" showIcon message="Faqat ko'rish rejimi: tovarni tahrirlash uchun ruxsat yo'q." style={{ marginBottom: 16 }} />}
      {priceLocked && canEdit && (
        <Alert type="warning" showIcon message="Narxni o'zgartirish ruxsati yo'q — narxlar faqat ko'rish uchun." style={{ marginBottom: 16 }} />
      )}
      <Form
        form={form}
        layout="vertical"
        disabled={!canEdit}
        initialValues={{ is_active: true, vat_percent: '0', min_stock: '0', is_weighted: false, track_expiry: false, requires_marking: false }}
      >
        <Row gutter={16}>
          <Col xs={24} xl={16}>
            <Card variant="borderless" title="Asosiy ma'lumotlar" style={{ marginBottom: 16 }}>
              <Row gutter={16}>
                <Col xs={24} md={12}>
                  <Form.Item name="name" label="Nomi" rules={[{ required: true, message: 'Nomini kiriting' }]}>
                    <Input />
                  </Form.Item>
                </Col>
                <Col xs={12} md={6}>
                  <Form.Item name="sku" label="SKU / artikul">
                    <Input />
                  </Form.Item>
                </Col>
                <Col xs={12} md={6}>
                  <Form.Item name="unit" label="Asosiy birlik" rules={[{ required: true }]}>
                    <Select options={(units ?? []).map((u) => ({ value: u.id, label: `${u.name} (${u.short_name})` }))} />
                  </Form.Item>
                </Col>
                <Col xs={24} md={12}>
                  <Form.Item name="category" label="Kategoriya">
                    <RefSelect<Category> url="categories/" allowClear placeholder="Tanlang" getLabel={(c) => (c.parent_name ? `${c.parent_name} / ${c.name}` : c.name)} />
                  </Form.Item>
                </Col>
                <Col xs={12} md={6}>
                  <Form.Item name="min_stock" label="Minimal qoldiq" tooltip="Qoldiq shundan kam bo'lsa ogohlantiriladi">
                    <QtyInput />
                  </Form.Item>
                </Col>
                <Col xs={12} md={6}>
                  <Form.Item name="vat_percent" label="QQS, %">
                    <InputNumber<string> stringMode min="0" max="100" style={{ width: '100%' }} />
                  </Form.Item>
                </Col>
                <Col xs={24} md={12}>
                  <Form.Item name="ikpu_code" label="MXIK (IKPU) kodi">
                    <Input maxLength={20} />
                  </Form.Item>
                </Col>
                <Col xs={24} md={12}>
                  <Form.Item name="description" label="Tavsif">
                    <Input.TextArea rows={1} autoSize={{ minRows: 1, maxRows: 4 }} />
                  </Form.Item>
                </Col>
              </Row>
              <Space size="large" wrap>
                <Form.Item name="is_weighted" label="Tarozida tortiladi" valuePropName="checked">
                  <Switch />
                </Form.Item>
                {isWeighted && (
                  <Form.Item name="plu_code" label="PLU kodi" rules={[{ required: true, message: 'PLU kerak' }]}>
                    <Input maxLength={10} style={{ width: 120 }} />
                  </Form.Item>
                )}
                <Form.Item name="track_expiry" label="Yaroqlilik muddati kuzatiladi" valuePropName="checked">
                  <Switch />
                </Form.Item>
                <Form.Item name="requires_marking" label="Markirovka talab qilinadi" valuePropName="checked">
                  <Switch />
                </Form.Item>
                <Form.Item name="is_active" label="Faol" valuePropName="checked">
                  <Switch />
                </Form.Item>
              </Space>
            </Card>
          </Col>
          <Col xs={24} xl={8}>
            {product && (
              <Card variant="borderless" title="Ombor" style={{ marginBottom: 16 }}>
                <Descriptions column={1} size="small">
                  <Descriptions.Item label="Qoldiq">
                    <Qty value={product.stock_quantity} unit={product.unit_name} />{' '}
                    {product.is_low && <Tag color="orange">Kam qolgan</Tag>}
                  </Descriptions.Item>
                  {product.last_cost_price !== undefined && (
                    <Descriptions.Item label="Oxirgi tannarx">
                      <Money value={product.last_cost_price} />
                    </Descriptions.Item>
                  )}
                  <Descriptions.Item label="Chakana narx">
                    <Money value={product.retail_price} />
                  </Descriptions.Item>
                  <Descriptions.Item label="Yaratilgan">{fmtDateTime(product.created_at)}</Descriptions.Item>
                  <Descriptions.Item label="O'zgartirilgan">{fmtDateTime(product.updated_at)}</Descriptions.Item>
                </Descriptions>
              </Card>
            )}
            <Card variant="borderless" size="small">
              <Typography.Paragraph type="secondary" style={{ margin: 0 }}>
                Qoldiq asosiy birlikda yuritiladi. Har bir qadoq (blok, yashik) asosiy birlikka nisbati bilan beriladi, o'z
                shtrix-kodlari va narxlariga ega bo'ladi. Narx: qadoq × narx turi × minimal miqdor.
              </Typography.Paragraph>
            </Card>
          </Col>
        </Row>

        <Form.List name="packages">
          {(fields, { add, remove }) => (
            <Card
              variant="borderless"
              title="Qadoqlar, shtrix-kodlar va narxlar"
              extra={
                <Button
                  icon={<PlusOutlined />}
                  onClick={() => add({ name: '', ratio: undefined, is_base: false, is_active: true, barcodes: [], prices: [] })}
                >
                  Qadoq qo'shish
                </Button>
              }
            >
              {fields.map((f) => {
                const pk = packages?.[f.name]
                const isBase = !!pk?.is_base
                // Narxli mavjud qadoq nisbati o'zgarsa birlik narxi ham o'zgaradi — price.change kerak
                const ratioLocked = priceLocked && !!pk?.id && (pk?.prices?.length ?? 0) > 0
                return (
                  <Card
                    key={f.key}
                    type="inner"
                    size="small"
                    style={{ marginBottom: 12, borderColor: isBase ? '#91caff' : undefined }}
                    title={
                      <Space>
                        <Radio
                          checked={isBase}
                          disabled={!isBase && ratioLocked && Number(pk?.ratio) !== 1}
                          onChange={() => setBase(f.name)}
                        >
                          Asosiy qadoq
                        </Radio>
                        {isBase && <Tag color="blue">nisbat = 1</Tag>}
                        {pk?.is_active === false && <Tag>Nofaol</Tag>}
                      </Space>
                    }
                    extra={
                      <Button danger size="small" icon={<DeleteOutlined />} disabled={isBase} onClick={() => remove(f.name)}>
                        Olib tashlash
                      </Button>
                    }
                  >
                    <Form.Item name={[f.name, 'id']} hidden>
                      <Input />
                    </Form.Item>
                    <Form.Item name={[f.name, 'is_base']} hidden valuePropName="checked">
                      <Switch />
                    </Form.Item>
                    <Row gutter={12}>
                      <Col xs={12} md={5}>
                        <Form.Item name={[f.name, 'name']} label="Qadoq nomi" rules={[{ required: true, message: 'Nomi' }]}>
                          <Input placeholder="dona / blok / yashik" />
                        </Form.Item>
                      </Col>
                      <Col xs={12} md={4}>
                        <Form.Item
                          name={[f.name, 'ratio']}
                          label="Nisbat (asosiy birlikda)"
                          rules={[{ required: !isBase, message: 'Nisbat' }]}
                        >
                          <QtyInput disabled={isBase || ratioLocked} min="0.001" placeholder="10" />
                        </Form.Item>
                      </Col>
                      <Col xs={24} md={9}>
                        <Form.Item name={[f.name, 'barcodes']} label="Shtrix-kodlar">
                          <Select mode="tags" tokenSeparators={[',', ' ', ';']} placeholder="Skanerlang yoki yozib Enter bosing" open={false} />
                        </Form.Item>
                      </Col>
                      <Col xs={16} md={4}>
                        <Form.Item name={[f.name, 'ikpu_package_code']} label="Qadoq kodi (MXIK)">
                          <Input maxLength={20} />
                        </Form.Item>
                      </Col>
                      <Col xs={8} md={2}>
                        <Form.Item name={[f.name, 'is_active']} label="Faol" valuePropName="checked">
                          <Switch disabled={isBase} />
                        </Form.Item>
                      </Col>
                    </Row>
                    <Typography.Text strong>Narxlar</Typography.Text>
                    <PricesEditor pkgIndex={f.name} disabled={priceLocked || !canEdit} />
                  </Card>
                )
              })}
            </Card>
          )}
        </Form.List>
      </Form>
      {product && <PriceHistoryDrawer product={history ? product : null} onClose={() => setHistory(false)} />}
    </Page>
  )
}
