import { Form, Input, Switch, Tag } from 'antd'
import type { PriceType } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'

export default function PriceTypes() {
  return (
    <CrudPage<PriceType>
      title="Narx turlari"
      entity="Narx turi"
      url="price-types/"
      writePerm="category.manage"
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Standart', dataIndex: 'is_default', render: (v) => (v ? <Tag color="blue">Standart (chakana)</Tag> : '—') },
      ]}
      initialValues={{ is_default: false }}
      form={() => (
        <>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input placeholder="Optom" />
          </Form.Item>
          <Form.Item
            name="is_default"
            label="Standart narx turi"
            valuePropName="checked"
            extra="Mijoz tanlanmagan yoki mijozda narx turi bo'lmaganda shu narx ishlatiladi. Faqat bittasi standart bo'ladi."
          >
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
