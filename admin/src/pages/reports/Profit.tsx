import { useQuery } from '@tanstack/react-query'
import { Card, Col, DatePicker, Radio, Row, Table, Typography } from 'antd'
import dayjs, { type Dayjs } from 'dayjs'
import { useState } from 'react'
import { CartesianGrid, Legend, Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { api } from '../../api/client'
import { Money, Qty, StatCard } from '../../components/display'
import { Page, Toolbar } from '../../components/Page'
import { fmtDate, fmtMoney, fmtNum, num, toApiDate } from '../../lib/format'

// Pul/miqdor/foiz API'dan satr bo'lib keladi ("12000.00", "1.000"): hisob/grafik/tartiblash num() orqali
interface ProfitRow {
  id: number | string
  name: string
  quantity?: string
  revenue: string
  cost: string
  profit: string
  margin_percent?: string
}
interface ProfitReport {
  date_from: string
  date_to: string
  summary: {
    revenue: string
    cost: string
    gross_profit: string
    expenses: string
    write_offs: string
    inventory_shortage: string
    inventory_surplus: string
    net_profit: string
  }
  expenses_by_category: { category__name: string; total: string }[]
  rows: ProfitRow[]
}

export const MAX_REPORT_DAYS = 366

export function useRange(days = 30) {
  return useState<[Dayjs, Dayjs]>([dayjs().subtract(days - 1, 'day'), dayjs()])
}

export function RangePicker({ value, onChange }: { value: [Dayjs, Dayjs]; onChange: (v: [Dayjs, Dayjs]) => void }) {
  return (
    <DatePicker.RangePicker
      format="DD.MM.YYYY"
      allowClear={false}
      value={value}
      onChange={(r) => r?.[0] && r?.[1] && onChange([r[0], r[1]])}
      // Backend bitta hisobot davrini MAX_REPORT_DAYS kun bilan cheklaydi
      disabledDate={(current, info) => !!info?.from && Math.abs(current.diff(info.from, 'day')) >= MAX_REPORT_DAYS}
      presets={[
        { label: 'Bugun', value: [dayjs(), dayjs()] },
        { label: '7 kun', value: [dayjs().subtract(6, 'day'), dayjs()] },
        { label: '30 kun', value: [dayjs().subtract(29, 'day'), dayjs()] },
        { label: 'Shu oy', value: [dayjs().startOf('month'), dayjs()] },
        { label: "O'tgan oy", value: [dayjs().subtract(1, 'month').startOf('month'), dayjs().subtract(1, 'month').endOf('month')] },
      ]}
    />
  )
}

export default function Profit() {
  const [range, setRange] = useRange()
  const [groupBy, setGroupBy] = useState<'product' | 'category' | 'day'>('product')
  const params = { date_from: toApiDate(range[0]), date_to: toApiDate(range[1]), group_by: groupBy }
  const { data, isFetching } = useQuery({
    queryKey: ['reports/profit/', params],
    queryFn: () => api.get<ProfitReport>('reports/profit/', { params }).then((r) => r.data),
  })
  const s = data?.summary

  return (
    <Page title="Foyda hisoboti" card={false}>
      <Card variant="borderless" style={{ marginBottom: 16 }}>
        <Toolbar>
          <RangePicker value={range} onChange={setRange} />
          <Radio.Group
            optionType="button"
            value={groupBy}
            onChange={(e) => setGroupBy(e.target.value)}
            options={[
              { value: 'product', label: "Tovar bo'yicha" },
              { value: 'category', label: "Kategoriya bo'yicha" },
              { value: 'day', label: "Kun bo'yicha" },
            ]}
          />
        </Toolbar>
        <Row gutter={[12, 12]}>
          <Col xs={12} md={6}>
            <StatCard title="Tushum" value={s?.revenue} money />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Tannarx" value={s?.cost} money />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Yalpi foyda" value={s?.gross_profit} money color="#389e0d" />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Sof foyda" value={s?.net_profit} money color={num(s?.net_profit) < 0 ? '#cf1322' : '#237804'} />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Xarajatlar" value={s?.expenses} money color="#cf1322" />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Hisobdan chiqarishlar" value={s?.write_offs} money color="#cf1322" />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Inventarizatsiya kamomadi" value={s?.inventory_shortage} money color="#cf1322" />
          </Col>
          <Col xs={12} md={6}>
            <StatCard title="Inventarizatsiya ortiqchasi" value={s?.inventory_surplus} money />
          </Col>
        </Row>
        <Typography.Paragraph type="secondary" style={{ marginTop: 12, marginBottom: 0 }}>
          Sof foyda = yalpi foyda − xarajatlar − hisobdan chiqarishlar − kamomad + ortiqcha. Davr: {fmtDate(data?.date_from)} — {fmtDate(data?.date_to)}
        </Typography.Paragraph>
      </Card>
      <Row gutter={16}>
        <Col xs={24} xl={16}>
          <Card variant="borderless" title="Foyda tafsiloti" style={{ marginBottom: 16 }}>
            {groupBy === 'day' && (data?.rows.length ?? 0) > 0 && (
              <ResponsiveContainer width="100%" height={260}>
                <LineChart data={(data?.rows ?? []).map((r) => ({ ...r, label: dayjs(String(r.name)).format('DD.MM'), revenue: num(r.revenue), profit: num(r.profit) }))}>
                  <CartesianGrid strokeDasharray="3 3" vertical={false} />
                  <XAxis dataKey="label" tick={{ fontSize: 11 }} />
                  <YAxis tickFormatter={(v) => fmtNum(num(v) / 1000, 0) + 'k'} width={60} tick={{ fontSize: 11 }} />
                  <Tooltip formatter={(v) => fmtMoney(v)} />
                  <Legend />
                  <Line type="monotone" dataKey="revenue" name="Tushum" stroke="#1677ff" />
                  <Line type="monotone" dataKey="profit" name="Foyda" stroke="#52c41a" />
                </LineChart>
              </ResponsiveContainer>
            )}
            <Table<ProfitRow>
              rowKey="id"
              size="small"
              loading={isFetching}
              dataSource={data?.rows ?? []}
              pagination={{ pageSize: 50, hideOnSinglePage: true }}
              scroll={{ x: 'max-content' }}
              columns={[
                { title: groupBy === 'day' ? 'Kun' : groupBy === 'category' ? 'Kategoriya' : 'Tovar', dataIndex: 'name', render: (v) => (groupBy === 'day' ? fmtDate(v) : v) },
                ...(groupBy !== 'day'
                  ? [{ title: 'Miqdor', dataIndex: 'quantity', align: 'right' as const, render: (v: string) => <Qty value={v} /> }]
                  : []),
                { title: 'Tushum', dataIndex: 'revenue', align: 'right', sorter: (a, b) => num(a.revenue) - num(b.revenue), render: (v) => <Money value={v} /> },
                { title: 'Tannarx', dataIndex: 'cost', align: 'right', render: (v) => <Money value={v} /> },
                { title: 'Foyda', dataIndex: 'profit', align: 'right', sorter: (a, b) => num(a.profit) - num(b.profit), render: (v) => <Money value={v} strong /> },
                ...(groupBy !== 'day'
                  ? [{ title: 'Marja', dataIndex: 'margin_percent', align: 'right' as const, render: (v: string) => `${fmtNum(v)}%` }]
                  : []),
              ]}
            />
          </Card>
        </Col>
        <Col xs={24} xl={8}>
          <Card variant="borderless" title="Xarajatlar kategoriya bo'yicha">
            <Table
              rowKey={(r) => r.category__name}
              size="small"
              pagination={false}
              dataSource={data?.expenses_by_category ?? []}
              columns={[
                { title: 'Kategoriya', dataIndex: 'category__name' },
                { title: 'Summa', dataIndex: 'total', align: 'right', render: (v) => <Money value={v} /> },
              ]}
            />
          </Card>
        </Col>
      </Row>
    </Page>
  )
}
