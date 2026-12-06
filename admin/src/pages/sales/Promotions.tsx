import { DeleteOutlined, PlusOutlined } from '@ant-design/icons'
import { Button, Col, DatePicker, Form, Input, InputNumber, Radio, Row, Select, Space, Switch, Tag } from 'antd'
import dayjs from 'dayjs'
import type { Category, ProductListItem, Promotion } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag, PROMO_TYPE, toOptions } from '../../components/display'
import { BoolSelect, MoneyInput, QtyInput, RefSelect, RemoteSelect } from '../../components/inputs'
import { fmtDateTime, fmtMoney, fmtNum } from '../../lib/format'

/* eslint-disable @typescript-eslint/no-explicit-any */
const VALUE_LABEL: Record<string, string> = {
  percent: 'Chegirma foizi, %',
  fixed_amount: "Chegirma summasi (har bir qadoqdan), so'm",
  receipt_threshold: 'Chek chegirmasi foizi, %',
  bundle: "Komplekt narxi, so'm",
}

function describe(p: Promotion) {
  switch (p.type) {
    case 'percent':
      return `${fmtNum(p.value)}%`
    case 'fixed_amount':
      return `−${fmtMoney(p.value)}`
    case 'buy_x_get_y':
      return `${fmtNum(p.buy_quantity, 3)} + ${fmtNum(p.free_quantity, 3)} tekin`
    case 'receipt_threshold':
      return `${fmtNum(p.value)}% (chek ≥ ${fmtMoney(p.min_receipt_amount)})`
    case 'bundle':
      return `Komplekt: ${fmtMoney(p.value)}`
  }
}

function ItemsEditor({ type }: { type: string }) {
  const form = Form.useFormInstance()
  const items = (Form.useWatch('items', form) ?? form.getFieldValue('items') ?? []) as any[]
  const bundle = type === 'bundle'
  return (
    <Form.List name="items">
      {(fields, { add, remove }) => (
        <>
          {fields.map((f) => {
            const kind = bundle ? 'product' : (items[f.name]?.kind ?? 'product')
            return (
              <Space key={f.key} align="start" wrap style={{ display: 'flex', marginBottom: 8 }}>
                {!bundle && (
                  <Form.Item name={[f.name, 'kind']} initialValue="product" noStyle>
                    <Radio.Group
                      optionType="button"
                      options={[
                        { value: 'product', label: 'Tovar' },
                        { value: 'category', label: 'Kategoriya' },
                      ]}
                    />
                  </Form.Item>
                )}
                {kind === 'product' ? (
                  <Form.Item name={[f.name, 'product']} rules={[{ required: true, message: 'Tovar' }]} style={{ marginBottom: 0 }}>
                    <RemoteSelect<ProductListItem>
                      url="products/"
                      placeholder="Tovar"
                      style={{ width: 300 }}
                      initialLabel={items[f.name]?.product_name}
                      getLabel={(p) => p.name}
                    />
                  </Form.Item>
                ) : (
                  <Form.Item name={[f.name, 'category']} rules={[{ required: true, message: 'Kategoriya' }]} style={{ marginBottom: 0 }}>
                    <RefSelect<Category> url="categories/" placeholder="Kategoriya" style={{ width: 300 }} getLabel={(c) => c.name} />
                  </Form.Item>
                )}
                {bundle && (
                  <Form.Item name={[f.name, 'quantity']} preserve rules={[{ required: true, message: 'Miqdor' }]} style={{ marginBottom: 0 }}>
                    <QtyInput min="0.001" placeholder="Miqdor" style={{ width: 110 }} />
                  </Form.Item>
                )}
                <Button type="text" danger icon={<DeleteOutlined />} onClick={() => remove(f.name)} />
              </Space>
            )
          })}
          <Button type="dashed" icon={<PlusOutlined />} onClick={() => add({ kind: 'product' })}>
            {bundle ? "Komplektga tovar qo'shish" : "Tovar yoki kategoriya qo'shish"}
          </Button>
        </>
      )}
    </Form.List>
  )
}

function PromoForm({ initialType }: { initialType?: Promotion['type'] }) {
  const form = Form.useFormInstance()
  const type = Form.useWatch('type', form) ?? initialType ?? 'percent'
  return (
    <>
      <Row gutter={12}>
        <Col span={14}>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input />
          </Form.Item>
        </Col>
        <Col span={10}>
          <Form.Item name="type" label="Turi" rules={[{ required: true }]}>
            <Select options={toOptions(PROMO_TYPE)} />
          </Form.Item>
        </Col>
        {type !== 'buy_x_get_y' && (
          <Col span={12}>
            <Form.Item name="value" label={VALUE_LABEL[type]} rules={[{ required: true }]}>
              {type === 'percent' || type === 'receipt_threshold' ? (
                <InputNumber<string> stringMode min="0" max="100" style={{ width: '100%' }} />
              ) : (
                <MoneyInput />
              )}
            </Form.Item>
          </Col>
        )}
        {type === 'buy_x_get_y' && (
          <>
            <Col span={12}>
              <Form.Item name="buy_quantity" label="N ta olsa" rules={[{ required: true }]}>
                <QtyInput min="0.001" />
              </Form.Item>
            </Col>
            <Col span={12}>
              <Form.Item name="free_quantity" label="M ta tekin" rules={[{ required: true }]}>
                <QtyInput min="0.001" />
              </Form.Item>
            </Col>
          </>
        )}
        {type === 'receipt_threshold' && (
          <Col span={12}>
            <Form.Item name="min_receipt_amount" label="Chek summasi kamida" rules={[{ required: true }]}>
              <MoneyInput />
            </Form.Item>
          </Col>
        )}
        <Col span={8}>
          <Form.Item name="starts_at" label="Boshlanish" rules={[{ required: true }]}>
            <DatePicker showTime format="DD.MM.YYYY HH:mm" style={{ width: '100%' }} />
          </Form.Item>
        </Col>
        <Col span={8}>
          <Form.Item name="ends_at" label="Tugash (ixtiyoriy)">
            <DatePicker showTime format="DD.MM.YYYY HH:mm" style={{ width: '100%' }} />
          </Form.Item>
        </Col>
        <Col span={4}>
          <Form.Item
            name="priority"
            label="Ustuvorlik"
            tooltip="Bir tovarga bir nechta aksiya to'g'ri kelsa, chegirmasi kattasi qo'llanadi. Ustuvorlik faqat chegirmalar teng bo'lganda hal qiladi."
          >
            <InputNumber style={{ width: '100%' }} />
          </Form.Item>
        </Col>
        <Col span={4}>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </Col>
      </Row>
      {type !== 'receipt_threshold' && (
        <Form.Item label={type === 'bundle' ? 'Komplekt tarkibi' : "Aksiya qo'llanadigan tovarlar / kategoriyalar"} required>
          <ItemsEditor type={type} />
        </Form.Item>
      )}
    </>
  )
}

export default function Promotions() {
  return (
    <CrudPage<Promotion>
      title="Aksiyalar"
      entity="Aksiya"
      url="promotions/"
      writePerm="promotion.manage"
      searchable
      modalWidth={760}
      filters={(t) => (
        <>
          <Select allowClear placeholder="Turi" style={{ width: 220 }} options={toOptions(PROMO_TYPE)} onChange={(v) => t.setFilter('type', v)} />
          <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
        </>
      )}
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Turi', dataIndex: 'type_display' },
        { title: 'Shart', render: (_, p) => describe(p) },
        {
          title: 'Tovarlar',
          render: (_, p) => (
            <Space size={4} wrap style={{ maxWidth: 320 }}>
              {p.items.slice(0, 4).map((i, k) => (
                <Tag key={k}>
                  {i.product_name ?? i.category_name}
                  {i.quantity ? ` ×${fmtNum(i.quantity, 3)}` : ''}
                </Tag>
              ))}
              {p.items.length > 4 && <Tag>+{p.items.length - 4}</Tag>}
            </Space>
          ),
        },
        { title: 'Davr', render: (_, p) => `${fmtDateTime(p.starts_at)} — ${p.ends_at ? fmtDateTime(p.ends_at) : '∞'}` },
        { title: 'Ustuvorlik', dataIndex: 'priority' },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ type: 'percent', is_active: true, priority: 0, starts_at: dayjs().startOf('day'), items: [{ kind: 'product' }] }}
      toForm={(p) => ({
        ...p,
        value: String(Number(p.value)),
        buy_quantity: p.buy_quantity ?? undefined,
        free_quantity: p.free_quantity ?? undefined,
        min_receipt_amount: p.min_receipt_amount ?? undefined,
        starts_at: dayjs(p.starts_at),
        ends_at: p.ends_at ? dayjs(p.ends_at) : undefined,
        items: p.items.map((i) => ({ ...i, kind: i.category ? 'category' : 'product' })),
      })}
      fromForm={(v) => {
        const t = v.type
        return {
          name: v.name,
          type: t,
          value: t === 'buy_x_get_y' ? '0' : v.value,
          buy_quantity: t === 'buy_x_get_y' ? v.buy_quantity : null,
          free_quantity: t === 'buy_x_get_y' ? v.free_quantity : null,
          min_receipt_amount: t === 'receipt_threshold' ? v.min_receipt_amount : null,
          starts_at: v.starts_at?.toISOString(),
          ends_at: v.ends_at ? v.ends_at.toISOString() : null,
          priority: v.priority ?? 0,
          is_active: !!v.is_active,
          items:
            t === 'receipt_threshold'
              ? []
              : (v.items ?? []).map((i: any) => {
                  const kind = t === 'bundle' ? 'product' : (i.kind ?? 'product')
                  return {
                    product: kind === 'product' ? i.product : null,
                    category: kind === 'category' ? i.category : null,
                    quantity: t === 'bundle' ? i.quantity : null,
                  }
                }),
        }
      }}
      form={({ record }) => <PromoForm initialType={record?.type} />}
    />
  )
}
