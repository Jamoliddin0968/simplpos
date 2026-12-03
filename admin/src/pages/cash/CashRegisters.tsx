import { Form, Input, Switch, Tag } from 'antd'
import type { CashRegister } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag } from '../../components/display'

export default function CashRegisters() {
  return (
    <CrudPage<CashRegister>
      title="Kassalar"
      entity="Kassa"
      url="cash-registers/"
      writePerm="cashbox.manage"
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Fiskal modul', dataIndex: 'fiscal_module_serial', render: (v) => v || '—' },
        { title: 'Terminal ID', dataIndex: 'fiscal_terminal_id', render: (v) => v || '—' },
        { title: 'Oxirgi Z №', dataIndex: 'last_z_number' },
        { title: 'Smena', dataIndex: 'open_shift', render: (v) => (v ? <Tag color="processing">Ochiq #{v}</Tag> : <Tag>Yopiq</Tag>) },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ is_active: true }}
      form={() => (
        <>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input />
          </Form.Item>
          <Form.Item name="fiscal_module_serial" label="Fiskal modul seriya raqami">
            <Input />
          </Form.Item>
          <Form.Item name="fiscal_terminal_id" label="Fiskal terminal ID">
            <Input />
          </Form.Item>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
