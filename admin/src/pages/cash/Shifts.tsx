import { FileTextOutlined, LockOutlined, PlusOutlined, UserSwitchOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Alert, Button, Descriptions, Drawer, Form, Input, Select, Space, Spin, Table, Tag, Tooltip, Typography } from 'antd'
import { useState } from 'react'
import { api } from '../../api/client'
import type { CashRegister, Shift, ShiftReport } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, StatusTag } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { DateRangeFilter, MoneyInput, RefSelect } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb, showError } from '../../lib/feedback'
import { fmtDateTime, fmtMoney, num } from '../../lib/format'

/* eslint-disable @typescript-eslint/no-explicit-any */
export function ShiftReportView({ report }: { report: ShiftReport }) {
  const closed = report.status === 'closed'
  return (
    <>
      <Typography.Title level={5} style={{ marginTop: 0 }}>
        {closed ? `Z-hisobot №${report.z_number ?? '—'}` : 'X-hisobot (joriy holat, saqlanmaydi)'}
      </Typography.Title>
      <Descriptions bordered size="small" column={{ xs: 1, md: 2 }} style={{ marginBottom: 16 }}>
        <Descriptions.Item label="Kassa">{report.cash_register}</Descriptions.Item>
        <Descriptions.Item label="Smena">#{report.shift_id} <StatusTag status={report.status} /></Descriptions.Item>
        <Descriptions.Item label="Ochilgan">{fmtDateTime(report.opened_at)}</Descriptions.Item>
        <Descriptions.Item label="Yopilgan">{fmtDateTime(report.closed_at)}</Descriptions.Item>
        <Descriptions.Item label="Boshlang'ich naqd">{fmtMoney(report.opening_cash)}</Descriptions.Item>
        <Descriptions.Item label="Cheklar soni">
          {report.sales_count} {report.cancelled_count > 0 && <Tag color="red">{report.cancelled_count} ta bekor</Tag>}
        </Descriptions.Item>
        <Descriptions.Item label="Oraliq summa">{fmtMoney(report.subtotal)}</Descriptions.Item>
        <Descriptions.Item label="Chegirmalar">{fmtMoney(report.discount)}</Descriptions.Item>
        <Descriptions.Item label="Savdo jami">
          <Money value={report.total} strong />
        </Descriptions.Item>
        <Descriptions.Item label="QQS">{fmtMoney(report.vat)}</Descriptions.Item>
        <Descriptions.Item label="Nasiyaga berildi">{fmtMoney(report.debt_given)}</Descriptions.Item>
        <Descriptions.Item label="Qaytarishlar">
          {report.returns_count} ta · {fmtMoney(report.returns_total)}
        </Descriptions.Item>
        <Descriptions.Item label="Mijozlardan qarz to'lovi">{fmtMoney(report.customer_payments)}</Descriptions.Item>
        <Descriptions.Item label="Xarajatlar">{fmtMoney(report.expenses)}</Descriptions.Item>
        <Descriptions.Item label="Kassaga kirim">{fmtMoney(report.cash_in)}</Descriptions.Item>
        <Descriptions.Item label="Kassadan chiqim">{fmtMoney(report.cash_out)}</Descriptions.Item>
      </Descriptions>
      <Typography.Title level={5}>To'lov usullari bo'yicha</Typography.Title>
      <Table
        size="small"
        rowKey="payment_method_id"
        pagination={false}
        dataSource={report.by_method}
        style={{ marginBottom: 16 }}
        columns={[
          { title: 'Usul', dataIndex: 'payment_method' },
          { title: 'Kutilgan', dataIndex: 'expected', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Haqiqiy', dataIndex: 'actual', align: 'right', render: (v) => (v === null ? '—' : <Money value={v} />) },
          {
            title: 'Farq',
            dataIndex: 'difference',
            align: 'right',
            render: (v) =>
              v === null ? '—' : <Typography.Text type={num(v) < 0 ? 'danger' : num(v) > 0 ? 'success' : undefined}>{fmtMoney(v)}</Typography.Text>,
          },
        ]}
      />
      <Typography.Title level={5}>Kassirlar</Typography.Title>
      <Table
        size="small"
        rowKey={(r) => r.started_at}
        pagination={false}
        dataSource={report.cashiers}
        columns={[
          { title: 'Kassir', dataIndex: 'cashier' },
          { title: 'Boshladi', dataIndex: 'started_at', render: fmtDateTime },
          { title: 'Tugatdi', dataIndex: 'ended_at', render: (v) => (v ? fmtDateTime(v) : <Tag color="processing">Hozir</Tag>) },
          { title: 'Topshirilgan naqd', dataIndex: 'handover_cash', align: 'right', render: (v) => (v === null ? '—' : <Money value={v} />) },
        ]}
      />
    </>
  )
}

function ReportDrawer({ shiftId, onClose }: { shiftId: number | null; onClose: () => void }) {
  const { data, isFetching } = useQuery({
    queryKey: ['shifts/', shiftId, 'report'],
    queryFn: () => api.get<ShiftReport>(`shifts/${shiftId}/report/`).then((r) => r.data),
    enabled: !!shiftId,
  })
  return (
    <Drawer open={!!shiftId} width={820} title={`Smena #${shiftId ?? ''} hisoboti`} onClose={onClose} destroyOnHidden>
      {isFetching && !data ? <Spin /> : data && <ShiftReportView report={data} />}
    </Drawer>
  )
}

export function CloseShiftForm({ report }: { report: ShiftReport }) {
  const form = Form.useFormInstance()
  const actual = (Form.useWatch('actual', form) ?? {}) as Record<string, string>
  return (
    <>
      <Alert
        type="info"
        showIcon
        style={{ marginBottom: 12 }}
        message="Har bir to'lov usuli bo'yicha haqiqiy summani kiriting: naqd — sanalgan pul, karta/Click — terminal hisobotidan."
      />
      <Table
        size="small"
        rowKey="payment_method_id"
        pagination={false}
        dataSource={report.by_method}
        locale={{ emptyText: "Bu smenada to'lovlar bo'lmagan" }}
        columns={[
          { title: 'Usul', dataIndex: 'payment_method' },
          { title: 'Kutilgan', dataIndex: 'expected', align: 'right', render: (v) => <Money value={v} /> },
          {
            title: 'Haqiqiy',
            width: 200,
            render: (_, r) => (
              <Form.Item name={['actual', String(r.payment_method_id)]} rules={[{ required: true, message: 'Kiriting' }]} noStyle>
                <MoneyInput />
              </Form.Item>
            ),
          },
          {
            title: 'Farq',
            align: 'right',
            render: (_, r) => {
              const v = actual[String(r.payment_method_id)]
              if (v === undefined || v === null || v === '') return '—'
              const d = num(v) - num(r.expected)
              return <Typography.Text type={d < 0 ? 'danger' : d > 0 ? 'success' : undefined}>{fmtMoney(d)}</Typography.Text>
            },
          },
        ]}
      />
      <Form.Item name="note" label="Izoh" style={{ marginTop: 12 }}>
        <Input.TextArea rows={2} />
      </Form.Item>
    </>
  )
}

export default function Shifts() {
  const { can } = useAuth()
  const qc = useQueryClient()
  const t = useTable<Shift>('shifts/', { urlFilters: ['status', 'cash_register'] })
  const [opening, setOpening] = useState(false)
  const [reportId, setReportId] = useState<number | null>(null)
  const [closing, setClosing] = useState<{ shift: Shift; report: ShiftReport } | null>(null)
  const [changing, setChanging] = useState<Shift | null>(null)
  const [zReport, setZReport] = useState<ShiftReport | null>(null)

  const startClose = async (s: Shift) => {
    try {
      const { data } = await api.get<ShiftReport>(`shifts/${s.id}/report/`)
      setClosing({ shift: s, report: data })
    } catch (e) {
      showError(e)
    }
  }

  return (
    <Page
      title="Smenalar"
      extra={
        can('shift.open') && (
          <Button type="primary" icon={<PlusOutlined />} onClick={() => setOpening(true)}>
            Smena ochish
          </Button>
        )
      }
    >
      <Toolbar>
        <RefSelect<CashRegister> url="cash-registers/" allowClear placeholder="Kassa" getLabel={(c) => c.name} onChange={(v) => t.setFilter('cash_register', v)} />
        <Select
          allowClear
          placeholder="Holati"
          style={{ width: 150 }}
          value={t.filters.status as string | undefined}
          options={[
            { value: 'open', label: 'Ochiq' },
            { value: 'closed', label: 'Yopilgan' },
          ]}
          onChange={(v) => t.setFilter('status', v)}
        />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ opened_at__date__gte: a, opened_at__date__lte: b })} />
      </Toolbar>
      <Table<Shift>
        {...t.tableProps}
        columns={[
          { title: 'ID', dataIndex: 'id', width: 70 },
          { title: 'Kassa', dataIndex: 'cash_register_name' },
          { title: 'Holati', dataIndex: 'status', render: (v) => <StatusTag status={v} /> },
          { title: 'Z №', dataIndex: 'z_number', render: (v) => v ?? '—' },
          { title: 'Ochilgan', render: (_, r) => `${fmtDateTime(r.opened_at)} · ${r.opened_by_name}` },
          { title: "Boshlang'ich naqd", dataIndex: 'opening_cash', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Faol kassir', dataIndex: 'active_cashier', render: (v) => v?.name ?? '—' },
          { title: 'Yopilgan', render: (_, r) => (r.closed_at ? `${fmtDateTime(r.closed_at)} · ${r.closed_by_name}` : '—') },
          {
            key: 'a',
            fixed: 'right',
            render: (_, r) => (
              <Space size={4}>
                {can('shift.open') && (
                  <Tooltip title={r.status === 'open' ? 'X-hisobot' : 'Z-hisobot'}>
                    <Button size="small" icon={<FileTextOutlined />} onClick={() => setReportId(r.id)} />
                  </Tooltip>
                )}
                {r.status === 'open' && can('shift.open') && (
                  <Tooltip title="Kassirni almashtirish">
                    <Button size="small" icon={<UserSwitchOutlined />} onClick={() => setChanging(r)} />
                  </Tooltip>
                )}
                {r.status === 'open' && can('shift.close') && (
                  <Button size="small" type="primary" danger icon={<LockOutlined />} onClick={() => startClose(r)}>
                    Yopish
                  </Button>
                )}
              </Space>
            ),
          },
        ]}
      />

      <FormModal<{ cash_register: number; opening_cash: string }>
        open={opening}
        title="Smena ochish"
        initialValues={{ opening_cash: '0' }}
        onClose={() => setOpening(false)}
        onSubmit={async (v) => {
          await api.post('shifts/open/', v)
          fb.message.success('Smena ochildi')
          await qc.invalidateQueries()
        }}
      >
        <Form.Item name="cash_register" label="Kassa" rules={[{ required: true, message: 'Kassani tanlang' }]}>
          <RefSelect<CashRegister>
            url="cash-registers/"
            getLabel={(c) => c.name + (c.open_shift ? ` (ochiq smena #${c.open_shift})` : '')}
            filter={(c) => c.is_active}
          />
        </Form.Item>
        <Form.Item name="opening_cash" label="Boshlang'ich naqd pul">
          <MoneyInput />
        </Form.Item>
      </FormModal>

      <FormModal<{ cashier: number; handover_cash?: string }>
        open={!!changing}
        title={`Kassirni almashtirish: smena #${changing?.id ?? ''}`}
        onClose={() => setChanging(null)}
        onSubmit={async (v) => {
          await api.post(`shifts/${changing!.id}/change_cashier/`, { cashier: v.cashier, handover_cash: v.handover_cash || null })
          fb.message.success('Kassir almashtirildi')
          await qc.invalidateQueries()
        }}
      >
        <Typography.Paragraph>Joriy kassir: {changing?.active_cashier?.name ?? '—'}</Typography.Paragraph>
        <Form.Item name="cashier" label="Yangi kassir" rules={[{ required: true }]}>
          <RefSelect<{ id: number; full_name: string }> url="users/cashiers/" getLabel={(u) => u.full_name} />
        </Form.Item>
        <Form.Item name="handover_cash" label="Topshirilgan naqd (ixtiyoriy)">
          <MoneyInput />
        </Form.Item>
      </FormModal>

      <FormModal<any>
        open={!!closing}
        width={760}
        title={`Smenani yopish: #${closing?.shift.id ?? ''} · ${closing?.shift.cash_register_name ?? ''}`}
        okText="Smenani yopish (Z-hisobot)"
        okDanger
        initialValues={
          closing
            ? { actual: Object.fromEntries(closing.report.by_method.map((m) => [String(m.payment_method_id), String(num(m.expected))])) }
            : undefined
        }
        onClose={() => setClosing(null)}
        onSubmit={async (v) => {
          const { data } = await api.post<ShiftReport>(`shifts/${closing!.shift.id}/close/`, {
            actual: v.actual ?? {},
            note: v.note ?? '',
          })
          fb.message.success(`Smena yopildi. Z-hisobot №${data.z_number}`)
          setZReport(data)
          await qc.invalidateQueries()
        }}
      >
        {closing && <CloseShiftForm report={closing.report} />}
      </FormModal>

      <ReportDrawer shiftId={reportId} onClose={() => setReportId(null)} />
      <Drawer open={!!zReport} width={820} title="Z-hisobot" onClose={() => setZReport(null)} destroyOnHidden>
        {zReport && <ShiftReportView report={zReport} />}
      </Drawer>
    </Page>
  )
}
