import { Form, Input, Switch } from 'antd'
import type { ExpenseCategory } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag } from '../../components/display'
import { RefSelect } from '../../components/inputs'
import { useRefList } from '../../hooks/useTable'

export default function ExpenseCategories() {
  const { data } = useRefList<ExpenseCategory>('expense-categories/')
  const nameOf = (id: number | null) => (id ? (data?.find((c) => c.id === id)?.name ?? `#${id}`) : '—')
  return (
    <CrudPage<ExpenseCategory>
      title="Xarajat turlari"
      entity="Xarajat turi"
      url="expense-categories/"
      writePerm="expense.manage"
      searchable
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Ota kategoriya', dataIndex: 'parent', render: nameOf },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ is_active: true }}
      fromForm={(v) => ({ ...v, parent: v.parent ?? null })}
      form={({ record }) => (
        <>
          <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
            <Input />
          </Form.Item>
          <Form.Item name="parent" label="Ota kategoriya">
            <RefSelect<ExpenseCategory>
              url="expense-categories/"
              allowClear
              placeholder="Yo'q"
              getLabel={(c) => c.name}
              filter={(c) => c.id !== record?.id}
            />
          </Form.Item>
          <Form.Item name="is_active" label="Faol" valuePropName="checked">
            <Switch />
          </Form.Item>
        </>
      )}
    />
  )
}
