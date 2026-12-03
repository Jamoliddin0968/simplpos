import { Col, Form, Input, InputNumber, Row, Switch } from 'antd'
import type { Customer, PriceType } from '../../api/types'
import { MoneyInput, RefSelect } from '../../components/inputs'

/* eslint-disable @typescript-eslint/no-explicit-any */
export function CustomerFormFields() {
  return (
    <>
      <Row gutter={12}>
        <Col span={24}>
          <Form.Item name="full_name" label="F.I.Sh." rules={[{ required: true }]}>
            <Input />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="phone" label="Telefon" rules={[{ required: true }]}>
            <Input placeholder="+998901234567" />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="extra_phone" label="Qo'shimcha telefon">
            <Input />
          </Form.Item>
        </Col>
        <Col span={24}>
          <Form.Item name="address" label="Manzil">
            <Input />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="price_type" label="Narx turi" extra="Bo'sh — standart (chakana) narx">
            <RefSelect<PriceType> url="price-types/" allowClear placeholder="Standart" getLabel={(p) => p.name} />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="debt_limit" label="Qarz limiti" extra="Bo'sh — cheklovsiz">
            <MoneyInput placeholder="Cheklovsiz" />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="default_debt_days" label="Standart nasiya muddati (kun)">
            <InputNumber min={0} style={{ width: '100%' }} />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="telegram_chat_id" label="Telegram chat ID">
            <Input />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="sms_enabled" label="SMS eslatma" valuePropName="checked">
            <Switch />
          </Form.Item>
        </Col>
        <Col span={12}>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </Col>
        <Col span={24}>
          <Form.Item name="note" label="Izoh">
            <Input.TextArea rows={2} />
          </Form.Item>
        </Col>
      </Row>
    </>
  )
}

export const customerToForm = (c: Customer) => ({
  ...c,
  debt_limit: c.debt_limit === null ? undefined : String(Number(c.debt_limit)),
})

export const customerFromForm = (v: Record<string, any>) => ({
  full_name: v.full_name,
  phone: v.phone,
  extra_phone: v.extra_phone ?? '',
  address: v.address ?? '',
  price_type: v.price_type ?? null,
  debt_limit: v.debt_limit === undefined || v.debt_limit === '' ? null : v.debt_limit,
  default_debt_days: v.default_debt_days ?? null,
  telegram_chat_id: v.telegram_chat_id ?? '',
  sms_enabled: !!v.sms_enabled,
  is_active: v.is_active ?? true,
  note: v.note ?? '',
})
