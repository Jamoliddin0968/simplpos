import { Form, Input, Switch } from 'antd'
import type { Unit } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { YesNo } from '../../components/display'

export default function Units() {
  return (
    <CrudPage<Unit>
      title="O'lchov birliklari"
      entity="Birlik"
      url="units/"
      writePerm="category.manage"
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Qisqa nomi', dataIndex: 'short_name' },
        { title: 'Kasr miqdor', dataIndex: 'allow_fraction', render: (v) => <YesNo value={v} /> },
      ]}
      initialValues={{ allow_fraction: false }}
      form={() => (
        <>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input placeholder="kilogramm" />
          </Form.Item>
          <Form.Item name="short_name" label="Qisqa nomi" rules={[{ required: true }]}>
            <Input placeholder="kg" />
          </Form.Item>
          <Form.Item name="allow_fraction" label="Kasr miqdorga ruxsat (masalan, 0.250 kg)" valuePropName="checked">
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
