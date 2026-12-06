import { CheckOutlined, DeleteOutlined, EditOutlined, PlusOutlined, StopOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Popconfirm, Select, Space, Table, Tooltip } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { ProductListItem, WriteOff, WriteOffItem } from '../../api/types'
import { Can, useAuth } from '../../auth/AuthContext'
import { Money, Qty, StatusTag, toOptions, WRITE_OFF_REASON } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { QtyInput, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb, run } from '../../lib/feedback'
import { fmtDate, fmtDateTime } from '../../lib/format'
import { BatchSelect } from './BatchSelect'

/* eslint-disable @typescript-eslint/no-explicit-any */
function ItemsEditor() {
  const form = Form.useFormInstance()
  const items = Form.useWatch('items', form) as any[] | undefined
  return (
    <Form.List name="items" rules={[{ validator: async (_, v) => { if (!v?.length) throw new Error('Kamida bitta qator kerak') } }]}>
      {(fields, { add, remove }, { errors }) => (
        <>
          <Table
            size="small"
            pagination={false}
            dataSource={fields}
            rowKey="key"
            columns={[
              {
                title: 'Tovar',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'product']} rules={[{ required: true, message: 'Tovar' }]}>
                    <RemoteSelect<ProductListItem>
                      url="products/"
                      params={{ in_stock: 'true' }}
                      placeholder="Tovar qidirish"
                      getLabel={(p) => `${p.name} (${p.stock_quantity} ${p.unit_name})`}
                      initialLabel={items?.[f.name]?.product_name}
                      style={{ width: 260 }}
                      onChange={(v) => {
                        form.setFieldValue(['items', f.name, 'product'], v)
                        form.setFieldValue(['items', f.name, 'batch'], undefined)
                      }}
                    />
                  </Form.Item>
                ),
              },
              {
                title: 'Partiya',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'batch']} rules={[{ required: true, message: 'Partiya' }]}>
                    <BatchSelect productId={items?.[f.name]?.product} style={{ width: 280 }} />
                  </Form.Item>
                ),
              },
              {
                title: 'Miqdor',
                width: 130,
                render: (_, f) => (
                  <Form.Item name={[f.name, 'quantity']} rules={[{ required: true, message: 'Miqdor' }]}>
                    <QtyInput min="0.001" />
                  </Form.Item>
                ),
              },
              { width: 40, render: (_, f) => <Button type="text" danger icon={<DeleteOutlined />} onClick={() => remove(f.name)} /> },
            ]}
          />
          <Form.ErrorList errors={errors} />
          <Button type="dashed" icon={<PlusOutlined />} style={{ marginTop: 8 }} onClick={() => add({})}>
            Qator qo'shish
          </Button>
        </>
      )}
    </Form.List>
  )
}

export default function WriteOffs() {
  const t = useTable<WriteOff>('write-offs/')
  const qc = useQueryClient()
  const { can } = useAuth()
  const showCost = can('stock.view_cost') // tannarx va summalar ruxsatsiz javobda kelmaydi
  const [editing, setEditing] = useState<WriteOff | null | undefined>(undefined)

  const act = (r: WriteOff, name: 'approve' | 'cancel', msg: string) =>
    run(() => api.post(`write-offs/${r.id}/${name}/`), msg).then((ok) => {
      if (ok) void qc.invalidateQueries()
    })

  return (
    <Page
      title="Hisobdan chiqarish"
      extra={
        <Button type="primary" icon={<PlusOutlined />} onClick={() => setEditing(null)}>
          Yangi hujjat
        </Button>
      }
    >
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Hujjat raqami" />
        <Select
          allowClear
          placeholder="Holati"
          style={{ width: 170 }}
          options={toOptions({ draft: 'Qoralama', approved: 'Tasdiqlangan', cancelled: 'Bekor qilingan' })}
          onChange={(v) => t.setFilter('status', v)}
        />
        <Select allowClear placeholder="Sabab" style={{ width: 180 }} options={toOptions(WRITE_OFF_REASON)} onChange={(v) => t.setFilter('reason', v)} />
      </Toolbar>
      <Table<WriteOff>
        {...t.tableProps}
        expandable={{
          expandedRowRender: (r) => (
            <Table<WriteOffItem>
              size="small"
              rowKey="id"
              pagination={false}
              dataSource={r.items}
              columns={[
                { title: 'Tovar', dataIndex: 'product_name' },
                { title: 'Partiya', dataIndex: 'batch', render: (v, i) => `#${v}${i.batch_expiry ? ` · ${fmtDate(i.batch_expiry)}` : ''}` },
                { title: 'Miqdor', dataIndex: 'quantity', align: 'right', render: (v) => <Qty value={v} /> },
                ...(showCost
                  ? [
                      { title: 'Tannarx', dataIndex: 'cost_price', align: 'right' as const, render: (v: string) => <Money value={v} /> },
                      { title: 'Summa', dataIndex: 'total', align: 'right' as const, render: (v: string) => <Money value={v} /> },
                    ]
                  : []),
              ]}
            />
          ),
        }}
        columns={[
          { title: 'Raqam', dataIndex: 'number' },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Sabab', dataIndex: 'reason', render: (v) => WRITE_OFF_REASON[v] ?? v },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          ...(showCost
            ? [{ title: 'Summa', dataIndex: 'total_amount', align: 'right' as const, render: (v: string) => <Money value={v} strong /> }]
            : []),
          { title: 'Yaratgan', dataIndex: 'created_by_name' },
          { title: 'Tasdiqlagan', render: (_, r) => (r.approved_by_name ? `${r.approved_by_name}, ${fmtDateTime(r.approved_at)}` : '—') },
          { title: 'Izoh', dataIndex: 'note' },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) =>
              r.status === 'draft' && (
                <Space size={4}>
                  <Tooltip title="Tahrirlash">
                    <Button size="small" icon={<EditOutlined />} onClick={() => setEditing(r)} />
                  </Tooltip>
                  {can('write_off.approve') && (
                    <Popconfirm title="Tasdiqlansinmi? Tovar partiyadan ayriladi." okText="Tasdiqlash" cancelText="Yo'q" onConfirm={() => act(r, 'approve', 'Tasdiqlandi')}>
                      <Button size="small" type="primary" icon={<CheckOutlined />}>
                        Tasdiqlash
                      </Button>
                    </Popconfirm>
                  )}
                  <Popconfirm title="Bekor qilinsinmi?" okText="Ha" cancelText="Yo'q" onConfirm={() => act(r, 'cancel', 'Bekor qilindi')}>
                    <Button size="small" danger icon={<StopOutlined />} />
                  </Popconfirm>
                </Space>
              ),
          },
        ]}
      />
      <Can perm="write_off.create">
        <FormModal
          open={editing !== undefined}
          width={860}
          title={editing ? `Hisobdan chiqarish ${editing.number}` : 'Yangi hisobdan chiqarish (qoralama)'}
          onClose={() => setEditing(undefined)}
          initialValues={
            editing
              ? { reason: editing.reason, note: editing.note, items: editing.items.map((i) => ({ ...i, quantity: String(Number(i.quantity)) })) }
              : { reason: 'expired', items: [{}] }
          }
          onSubmit={async (v: any) => {
            const payload = {
              reason: v.reason,
              note: v.note ?? '',
              items: (v.items ?? []).map((i: any) => ({ product: i.product, batch: i.batch, quantity: i.quantity })),
            }
            if (editing) await api.patch(`write-offs/${editing.id}/`, payload)
            else await api.post('write-offs/', payload)
            fb.message.success('Saqlandi')
            await qc.invalidateQueries()
          }}
        >
          <Space size="large" align="start" wrap>
            <Form.Item name="reason" label="Sabab" rules={[{ required: true }]}>
              <Select style={{ width: 200 }} options={toOptions(WRITE_OFF_REASON)} />
            </Form.Item>
            <Form.Item name="note" label="Izoh">
              <Input style={{ width: 400 }} />
            </Form.Item>
          </Space>
          <ItemsEditor />
        </FormModal>
      </Can>
    </Page>
  )
}
