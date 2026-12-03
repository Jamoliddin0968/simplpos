import { Form, Input, Switch } from 'antd'
import type { Category } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag } from '../../components/display'
import { BoolSelect, RefSelect } from '../../components/inputs'

type Node = Category & { children?: Node[] }

function buildTree(rows: Category[], search: string): Node[] {
  if (search) return rows
  const byId = new Map<number, Node>(rows.map((r) => [r.id, { ...r }]))
  const roots: Node[] = []
  for (const n of byId.values()) {
    const parent = n.parent ? byId.get(n.parent) : undefined
    if (parent) (parent.children ??= []).push(n)
    else roots.push(n)
  }
  return roots
}

export default function Categories() {
  return (
    <CrudPage<Category>
      title="Kategoriyalar"
      entity="Kategoriya"
      url="categories/"
      writePerm="category.manage"
      searchable
      mapRows={buildTree}
      filters={(t) => (
        <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
      )}
      columns={[
        { title: 'Nomi', dataIndex: 'name' },
        { title: 'Ota kategoriya', dataIndex: 'parent_name', render: (v) => v ?? '—' },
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
            <RefSelect<Category>
              url="categories/"
              allowClear
              placeholder="Yo'q (yuqori daraja)"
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
