import { PlusOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Form, Input, Radio, Select, Table, Tag } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { CashOperation } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { MoneyInput } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { OpenShiftSelect } from '../../components/shared'
import { useTable } from '../../hooks/useTable'
import { fb } from '../../lib/feedback'
import { fmtDateTime } from '../../lib/format'
import { InputNumber } from 'antd'

export default function CashOperations() {
  const t = useTable<CashOperation>('cash-operations/')
  const qc = useQueryClient()
  const { can } = useAuth()
  const [open, setOpen] = useState(false)
  return (
    <Page
      title="Kassa amaliyotlari (kirim / chiqim)"
      extra={
        <Button type="primary" icon={<PlusOutlined />} onClick={() => setOpen(true)}>
          Yangi amaliyot
        </Button>
      }
    >
      <Toolbar>
        <InputNumber placeholder="Smena ID" min={1} style={{ width: 130 }} onChange={(v) => t.setFilter('shift', v ?? undefined)} />
        <Select
          allowClear
          placeholder="Turi"
          style={{ width: 180 }}
          options={[
            { value: 'in', label: 'Kassaga kirim' },
            { value: 'out', label: 'Kassadan chiqim' },
          ]}
          onChange={(v) => t.setFilter('type', v)}
        />
      </Toolbar>
      <Table<CashOperation>
        {...t.tableProps}
        columns={[
          { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Smena', dataIndex: 'shift', render: (v) => `#${v}` },
          { title: 'Turi', dataIndex: 'type', render: (v) => (v === 'in' ? <Tag color="green">Kirim</Tag> : <Tag color="red">Chiqim</Tag>) },
          { title: 'Summa', dataIndex: 'amount', align: 'right', render: (v) => <Money value={v} strong /> },
          { title: 'Sabab', dataIndex: 'reason' },
          { title: 'Xodim', dataIndex: 'user_name' },
        ]}
      />
      <FormModal<{ shift: number; type: 'in' | 'out'; amount: string; reason: string }>
        open={open}
        title="Kassa amaliyoti"
        initialValues={{ type: 'in' }}
        onClose={() => setOpen(false)}
        onSubmit={async (v) => {
          await api.post('cash-operations/', v)
          fb.message.success('Saqlandi')
          await qc.invalidateQueries()
        }}
      >
        <Form.Item name="shift" label="Smena (ochiq)" rules={[{ required: true, message: 'Smenani tanlang' }]}>
          {can('report.cashier') ? <OpenShiftSelect allowClear={false} placeholder="Ochiq smena" /> : <InputNumber min={1} style={{ width: '100%' }} />}
        </Form.Item>
        <Form.Item name="type" label="Turi">
          <Radio.Group
            optionType="button"
            options={[
              { value: 'in', label: "Kassaga qo'yish" },
              { value: 'out', label: 'Kassadan olish (inkassatsiya)' },
            ]}
          />
        </Form.Item>
        <Form.Item name="amount" label="Summa" rules={[{ required: true }]}>
          <MoneyInput min="0.01" />
        </Form.Item>
        <Form.Item name="reason" label="Sabab" rules={[{ required: true }]}>
          <Input />
        </Form.Item>
      </FormModal>
    </Page>
  )
}
