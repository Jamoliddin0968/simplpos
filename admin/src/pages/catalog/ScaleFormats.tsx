import { Form, Input, InputNumber, Select, Switch } from 'antd'
import type { ScaleFormat } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag } from '../../components/display'

const VALUE_TYPE = { weight: "Og'irlik", price: 'Summa' }

export default function ScaleFormats() {
  return (
    <CrudPage<ScaleFormat>
      title="Tarozi shtrix-kod formatlari"
      entity="Format"
      url="scale-formats/"
      writePerm="settings.manage"
      columns={[
        { title: 'Prefiks', dataIndex: 'prefix' },
        { title: 'PLU uzunligi', dataIndex: 'plu_length' },
        { title: 'Qiymat turi', dataIndex: 'value_type', render: (v: 'weight' | 'price') => VALUE_TYPE[v] ?? v },
        { title: 'Qiymat uzunligi', dataIndex: 'value_length' },
        { title: "Bo'luvchi", dataIndex: 'divisor' },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ plu_length: 5, value_type: 'weight', value_length: 5, divisor: 1000, is_active: true }}
      form={() => (
        <>
          <Form.Item name="prefix" label="Prefiks" rules={[{ required: true, max: 3 }]} extra="Masalan: 21, 22">
            <Input maxLength={3} />
          </Form.Item>
          <Form.Item name="plu_length" label="PLU uzunligi" rules={[{ required: true }]}>
            <InputNumber min={1} max={10} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="value_type" label="Qiymat turi" rules={[{ required: true }]}>
            <Select options={Object.entries(VALUE_TYPE).map(([value, label]) => ({ value, label }))} />
          </Form.Item>
          <Form.Item name="value_length" label="Qiymat uzunligi" rules={[{ required: true }]}>
            <InputNumber min={1} max={10} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="divisor" label="Bo'luvchi" rules={[{ required: true }]} extra="Og'irlik grammda bo'lsa 1000">
            <InputNumber min={1} style={{ width: '100%' }} />
          </Form.Item>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
