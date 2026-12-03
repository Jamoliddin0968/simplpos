import { DollarOutlined, FileTextOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Col, Drawer, Form, Input, Row, Switch, Tooltip } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { Purchase, Supplier } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag, Money, SUPPLIER_TX_TYPE } from '../../components/display'
import { BoolSelect, RefSelect } from '../../components/inputs'
import { PaymentModal, StatementView } from '../../components/shared'
import { fb } from '../../lib/feedback'

export default function Suppliers() {
  const { can } = useAuth()
  const qc = useQueryClient()
  const [paying, setPaying] = useState<Supplier | null>(null)
  const [statement, setStatement] = useState<Supplier | null>(null)

  return (
    <>
      <CrudPage<Supplier>
        title="Ta'minotchilar"
        entity="Ta'minotchi"
        url="suppliers/"
        writePerm="supplier.manage"
        searchable
        tableOptions={{ ordering: 'name' }}
        filters={(t) => (
          <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
        )}
        columns={[
          { title: 'Nomi', dataIndex: 'name', key: 'name', sorter: true },
          { title: 'Mas\'ul shaxs', dataIndex: 'contact_person' },
          { title: 'Telefon', dataIndex: 'phone' },
          { title: 'INN', dataIndex: 'inn' },
          {
            title: 'Qarzimiz',
            dataIndex: 'debt_balance',
            key: 'debt_balance',
            sorter: true,
            align: 'right',
            render: (v) => <Money value={v} colored strong />,
          },
          { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
        ]}
        rowActions={(r) => (
          <>
            {can('supplier.payment') && (
              <Button size="small" icon={<DollarOutlined />} onClick={() => setPaying(r)}>
                To'lov
              </Button>
            )}
            {can('supplier.manage') && (
              <Tooltip title="Akt-sverka">
                <Button size="small" icon={<FileTextOutlined />} onClick={() => setStatement(r)} />
              </Tooltip>
            )}
          </>
        )}
        initialValues={{ is_active: true }}
        form={() => (
          <>
            <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
              <Input />
            </Form.Item>
            <Row gutter={12}>
              <Col span={12}>
                <Form.Item name="contact_person" label="Mas'ul shaxs">
                  <Input />
                </Form.Item>
              </Col>
              <Col span={12}>
                <Form.Item name="phone" label="Telefon">
                  <Input />
                </Form.Item>
              </Col>
              <Col span={12}>
                <Form.Item name="inn" label="INN">
                  <Input />
                </Form.Item>
              </Col>
              <Col span={12}>
                <Form.Item name="is_active" label="Faol" valuePropName="checked">
                  <Switch />
                </Form.Item>
              </Col>
            </Row>
            <Form.Item name="address" label="Manzil">
              <Input />
            </Form.Item>
            <Form.Item name="note" label="Izoh">
              <Input.TextArea rows={2} />
            </Form.Item>
          </>
        )}
      />
      <PaymentModal
        open={!!paying}
        title={`To'lov: ${paying?.name ?? ''}`}
        debt={paying?.debt_balance}
        onClose={() => setPaying(null)}
        extraFields={
          paying && (
            <Form.Item name="purchase" label="Kirim (faktura)" extra="Bo'sh qoldirilsa — umumiy to'lov">
              <RefSelect<Purchase>
                url="purchases/"
                params={{ supplier: paying.id, status: 'received' }}
                allowClear
                placeholder="Umumiy to'lov"
                getLabel={(p) => `${p.number} · ${Number(p.total_amount).toLocaleString('ru-RU')} so'm`}
              />
            </Form.Item>
          )
        }
        onSubmit={async (v) => {
          await api.post(`suppliers/${paying!.id}/pay/`, { ...v, purchase: v.purchase ?? null, shift: v.shift ?? null, note: v.note ?? '' })
          fb.message.success("To'lov saqlandi")
          await qc.invalidateQueries()
        }}
      />
      <Drawer open={!!statement} width={1000} title={`Akt-sverka: ${statement?.name ?? ''}`} onClose={() => setStatement(null)} destroyOnHidden>
        {statement && <StatementView url={`suppliers/${statement.id}/statement/`} typeLabels={SUPPLIER_TX_TYPE} />}
      </Drawer>
    </>
  )
}
