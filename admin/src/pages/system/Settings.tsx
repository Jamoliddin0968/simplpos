import { SaveOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Alert, Button, Col, Divider, Form, Input, InputNumber, Row, Spin, Switch } from 'antd'
import { useEffect, useState } from 'react'
import { api } from '../../api/client'
import type { StoreSettings } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Page } from '../../components/Page'
import { fb, showError } from '../../lib/feedback'

export default function Settings() {
  const { can } = useAuth()
  const canEdit = can('settings.manage')
  const qc = useQueryClient()
  const [form] = Form.useForm<StoreSettings>()
  const [saving, setSaving] = useState(false)
  const { data, isLoading } = useQuery({
    queryKey: ['settings/'],
    queryFn: () => api.get<StoreSettings>('settings/').then((r) => r.data),
  })
  useEffect(() => {
    if (data) form.setFieldsValue(data)
  }, [data, form])

  const save = async () => {
    let v: StoreSettings
    try {
      v = await form.validateFields()
    } catch {
      return
    }
    setSaving(true)
    try {
      const { data: saved } = await api.put<StoreSettings>('settings/', v)
      form.setFieldsValue(saved)
      fb.message.success('Sozlamalar saqlandi')
      await qc.invalidateQueries({ queryKey: ['settings/'] })
    } catch (e) {
      showError(e, form)
    } finally {
      setSaving(false)
    }
  }

  if (isLoading) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />

  return (
    <Page
      title="Do'kon sozlamalari"
      extra={
        canEdit && (
          <Button type="primary" icon={<SaveOutlined />} loading={saving} onClick={save}>
            Saqlash
          </Button>
        )
      }
    >
      {!canEdit && <Alert type="info" showIcon message="Faqat ko'rish: sozlamalarni o'zgartirish ruxsati yo'q." style={{ marginBottom: 16 }} />}
      <Form form={form} layout="vertical" disabled={!canEdit} style={{ maxWidth: 900 }}>
        <Row gutter={16}>
          <Col xs={24} md={12}>
            <Form.Item name="name" label="Do'kon nomi" rules={[{ required: true }]}>
              <Input />
            </Form.Item>
          </Col>
          <Col xs={24} md={12}>
            <Form.Item name="legal_name" label="Yuridik nomi">
              <Input />
            </Form.Item>
          </Col>
          <Col xs={12} md={8}>
            <Form.Item name="inn" label="INN">
              <Input />
            </Form.Item>
          </Col>
          <Col xs={12} md={8}>
            <Form.Item name="phone" label="Telefon">
              <Input />
            </Form.Item>
          </Col>
          <Col xs={12} md={8}>
            <Form.Item name="is_vat_payer" label="QQS to'lovchisi" valuePropName="checked">
              <Switch />
            </Form.Item>
          </Col>
          <Col span={24}>
            <Form.Item name="address" label="Manzil">
              <Input />
            </Form.Item>
          </Col>
        </Row>
        <Divider orientation="left">Chek</Divider>
        <Row gutter={16}>
          <Col xs={24} md={12}>
            <Form.Item name="receipt_header" label="Chek boshidagi matn">
              <Input.TextArea rows={3} />
            </Form.Item>
          </Col>
          <Col xs={24} md={12}>
            <Form.Item name="receipt_footer" label="Chek oxiridagi matn">
              <Input.TextArea rows={3} />
            </Form.Item>
          </Col>
        </Row>
        <Divider orientation="left">Ogohlantirish va eslatmalar</Divider>
        <Row gutter={16}>
          <Col xs={24} md={8}>
            <Form.Item name="expiry_warning_days" label="Muddat yaqinligi ogohlantirishi (kun)">
              <InputNumber min={0} style={{ width: '100%' }} />
            </Form.Item>
          </Col>
          <Col xs={24} md={8}>
            <Form.Item name="debt_reminder_days_before" label="Qarz muddatidan oldin eslatma (kun)">
              <InputNumber min={0} style={{ width: '100%' }} />
            </Form.Item>
          </Col>
          <Col xs={24} md={8}>
            <Form.Item name="overdue_reminder_interval_days" label="Muddati o'tgan qarz eslatmasi oralig'i (kun)">
              <InputNumber min={1} style={{ width: '100%' }} />
            </Form.Item>
          </Col>
          <Col xs={24} md={8}>
            <Form.Item
              name="default_debt_days"
              label="Nasiya muddati (kun, standart)"
              tooltip="Chekda muddat ko'rsatilmasa va mijozda alohida muddat bo'lmasa qo'llanadi"
            >
              <InputNumber min={0} style={{ width: '100%' }} />
            </Form.Item>
          </Col>
        </Row>
      </Form>
    </Page>
  )
}
