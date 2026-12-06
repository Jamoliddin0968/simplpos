import { CheckOutlined, DeleteOutlined, EditOutlined, PlusOutlined, StopOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Popconfirm, Select, Space, Table, Tooltip } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { ProductListItem, Purchase, Supplier, SupplierReturn, SupplierReturnItem } from '../../api/types'
import { Money, Qty, StatusTag, toOptions } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { QtyInput, RefSelect, RemoteSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb, run } from '../../lib/feedback'
import { fmtDate, fmtDateTime } from '../../lib/format'
import { BatchSelect } from '../stock/BatchSelect'

/* eslint-disable @typescript-eslint/no-explicit-any */
function ItemsEditor() {
  const form = Form.useFormInstance()
  const items = Form.useWatch('items', form) as any[] | undefined
  // Faqat shu ta'minotchi (va tanlangan kirim) partiyalari qaytariladi
  const supplier = Form.useWatch('supplier', form) as number | undefined
  const purchase = Form.useWatch('purchase', form) as number | null | undefined
  return (
    <Form.List name="items">
      {(fields, { add, remove }) => (
        <>
          <Table
            size="small"
            pagination={false}
            rowKey="key"
            dataSource={fields}
            columns={[
              {
                title: 'Tovar',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'product']} rules={[{ required: true, message: 'Tovar' }]}>
                    <RemoteSelect<ProductListItem>
                      url="products/"
                      params={{ in_stock: 'true' }}
                      placeholder="Tovar qidirish"
                      style={{ width: 240 }}
                      initialLabel={items?.[f.name]?.product_name}
                      getLabel={(p) => `${p.name} (${p.stock_quantity} ${p.unit_name})`}
                      onChange={() => form.setFieldValue(['items', f.name, 'batch'], undefined)}
                    />
                  </Form.Item>
                ),
              },
              {
                title: 'Partiya',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'batch']} rules={[{ required: true, message: 'Partiya' }]}>
                    <BatchSelect
                      productId={items?.[f.name]?.product}
                      supplierId={supplier}
                      purchaseId={purchase || undefined}
                      style={{ width: 280 }}
                    />
                  </Form.Item>
                ),
              },
              {
                title: 'Miqdor (asosiy birlikda)',
                render: (_, f) => (
                  <Form.Item name={[f.name, 'base_quantity']} rules={[{ required: true, message: 'Miqdor' }]}>
                    <QtyInput min="0.001" style={{ width: 120 }} />
                  </Form.Item>
                ),
              },
              { width: 40, render: (_, f) => <Button type="text" danger icon={<DeleteOutlined />} onClick={() => remove(f.name)} /> },
            ]}
          />
          <Button type="dashed" icon={<PlusOutlined />} style={{ marginTop: 8 }} onClick={() => add({})}>
            Qator qo'shish
          </Button>
        </>
      )}
    </Form.List>
  )
}

function ModalBody() {
  const form = Form.useFormInstance()
  const supplier = Form.useWatch('supplier', form)
  return (
    <>
      <Space size="middle" align="start" wrap>
        <Form.Item name="supplier" label="Ta'minotchi" rules={[{ required: true }]}>
          <RemoteSelect<Supplier> url="suppliers/" getLabel={(s) => s.name} style={{ width: 260 }} initialLabel={form.getFieldValue('supplier_name')} />
        </Form.Item>
        <Form.Item name="purchase" label="Kirim (ixtiyoriy)">
          <RefSelect<Purchase>
            url="purchases/"
            params={{ supplier, status: 'received' }}
            allowClear
            disabled={!supplier}
            style={{ width: 220 }}
            getLabel={(p) => `${p.number} (${fmtDate(p.created_at)})`}
          />
        </Form.Item>
        <Form.Item name="reason" label="Sabab">
          <Input style={{ width: 260 }} />
        </Form.Item>
      </Space>
      <ItemsEditor />
    </>
  )
}

export default function SupplierReturns() {
  const t = useTable<SupplierReturn>('supplier-returns/')
  const qc = useQueryClient()
  const [editing, setEditing] = useState<SupplierReturn | null | undefined>(undefined)
  const act = (r: SupplierReturn, name: 'complete' | 'cancel', msg: string) =>
    run(() => api.post(`supplier-returns/${r.id}/${name}/`), msg).then((ok) => {
      if (ok) void qc.invalidateQueries()
    })

  return (
    <Page
      title="Ta'minotchiga qaytarish"
      extra={
        <Button type="primary" icon={<PlusOutlined />} onClick={() => setEditing(null)}>
          Yangi qaytarish
        </Button>
      }
    >
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Raqam yoki ta'minotchi" />
        <RemoteSelect<Supplier> url="suppliers/" allowClear placeholder="Ta'minotchi" getLabel={(s) => s.name} onChange={(v) => t.setFilter('supplier', v)} />
        <Select
          allowClear
          placeholder="Holati"
          style={{ width: 170 }}
          options={toOptions({ draft: 'Qoralama', completed: 'Yakunlangan', cancelled: 'Bekor qilingan' })}
          onChange={(v) => t.setFilter('status', v)}
        />
      </Toolbar>
      <Table<SupplierReturn>
        {...t.tableProps}
        expandable={{
          expandedRowRender: (r) => (
            <Table<SupplierReturnItem>
              size="small"
              rowKey="id"
              pagination={false}
              dataSource={r.items}
              columns={[
                { title: 'Tovar', dataIndex: 'product_name' },
                { title: 'Partiya', dataIndex: 'batch', render: (v, i) => `#${v}${i.batch_expiry ? ` · ${fmtDate(i.batch_expiry)}` : ''}` },
                { title: 'Miqdor', dataIndex: 'base_quantity', align: 'right', render: (v) => <Qty value={v} /> },
                { title: 'Tannarx', dataIndex: 'cost_price', align: 'right', render: (v) => <Money value={v} /> },
                { title: 'Summa', dataIndex: 'total', align: 'right', render: (v) => <Money value={v} /> },
              ]}
            />
          ),
        }}
        columns={[
          { title: 'Raqam', dataIndex: 'number' },
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: "Ta'minotchi", dataIndex: 'supplier_name' },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Summa', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: 'Sabab', dataIndex: 'reason' },
          { title: 'Yakunlangan', dataIndex: 'completed_at', render: fmtDateTime },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) =>
              r.status === 'draft' && (
                <Space size={4}>
                  <Tooltip title="Tahrirlash">
                    <Button size="small" icon={<EditOutlined />} onClick={() => setEditing(r)} />
                  </Tooltip>
                  <Popconfirm
                    title="Yakunlansinmi? Tovar partiyadan ayriladi va ta'minotchi qarzi kamayadi."
                    okText="Yakunlash"
                    cancelText="Yo'q"
                    onConfirm={() => act(r, 'complete', 'Qaytarish yakunlandi')}
                  >
                    <Button size="small" type="primary" icon={<CheckOutlined />}>
                      Yakunlash
                    </Button>
                  </Popconfirm>
                  <Popconfirm title="Bekor qilinsinmi?" okText="Ha" cancelText="Yo'q" onConfirm={() => act(r, 'cancel', 'Bekor qilindi')}>
                    <Button size="small" danger icon={<StopOutlined />} />
                  </Popconfirm>
                </Space>
              ),
          },
        ]}
      />
      <FormModal
        open={editing !== undefined}
        width={900}
        title={editing ? `Qaytarish ${editing.number}` : "Yangi qaytarish (qoralama)"}
        onClose={() => setEditing(undefined)}
        initialValues={
          editing
            ? {
                supplier: editing.supplier,
                supplier_name: editing.supplier_name,
                purchase: editing.purchase,
                reason: editing.reason,
                items: editing.items.map((i) => ({ ...i, base_quantity: String(Number(i.base_quantity)) })),
              }
            : { items: [{}] }
        }
        onSubmit={async (v: any) => {
          const payload = {
            supplier: v.supplier,
            purchase: v.purchase ?? null,
            reason: v.reason ?? '',
            items: (v.items ?? []).map((i: any) => ({ product: i.product, batch: i.batch, base_quantity: i.base_quantity })),
          }
          if (editing) await api.patch(`supplier-returns/${editing.id}/`, payload)
          else await api.post('supplier-returns/', payload)
          fb.message.success('Saqlandi')
          await qc.invalidateQueries()
        }}
      >
        <ModalBody />
      </FormModal>
    </Page>
  )
}
