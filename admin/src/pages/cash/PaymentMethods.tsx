import { Form, Input, Select, Switch } from 'antd'
import type { PaymentMethod } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag, PAYMENT_TYPE, toOptions, YesNo } from '../../components/display'

export default function PaymentMethods() {
  return (
    <CrudPage<PaymentMethod>
      title="To'lov usullari"
      entity="To'lov usuli"
      url="payment-methods/"
      writePerm="cashbox.manage"
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Turi', dataIndex: 'type', render: (v) => PAYMENT_TYPE[v] ?? v },
        { title: 'Tranzaksiya raqami talab qilinadi', dataIndex: 'requires_reference', render: (v) => <YesNo value={v} /> },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ type: 'cash', requires_reference: false, is_active: true }}
      form={() => (
        <>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input />
          </Form.Item>
          <Form.Item name="type" label="Turi" rules={[{ required: true }]}>
            <Select options={toOptions(PAYMENT_TYPE)} />
          </Form.Item>
          <Form.Item name="requires_reference" label="Tranzaksiya raqami talab qilinadi" valuePropName="checked">
            <Switch />
          </Form.Item>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
