import { useQuery } from '@tanstack/react-query'
import { Card, Col, InputNumber, Row, Select, Space, Table, Tag, Typography } from 'antd'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../../api/client'
import { useAuth } from '../../auth/AuthContext'
import { Money, Qty } from '../../components/display'
import { Page, Toolbar } from '../../components/Page'
import { fmtDateTime, fmtNum, num, toApiDate } from '../../lib/format'
import { RangePicker, useRange } from './Profit'

// Pul/miqdor/foiz API'dan satr bo'lib keladi ("12000.00", "1.000")
interface AbcRow {
  id: number
  name: string
  quantity: string
  revenue: string
  cost?: string
  profit?: string
  margin_percent?: string
  share_percent: string
  cumulative_percent: string
  abc: 'A' | 'B' | 'C'
}
interface Dead {
  id: number
  name: string
  stock_quantity: string
  last_sale: string | null
}

const ABC_COLOR = { A: 'green', B: 'gold', C: 'red' }

export default function Abc() {
  const { can } = useAuth()
  const [range, setRange] = useRange(90)
  const [deadDays, setDeadDays] = useState(30)
  const [cls, setCls] = useState<string | undefined>()
  const params = { date_from: toApiDate(range[0]), date_to: toApiDate(range[1]), dead_days: deadDays }
  const { data, isFetching } = useQuery({
    queryKey: ['reports/abc/', params],
    queryFn: () => api.get<{ rows: AbcRow[]; dead_stock: Dead[] }>('reports/abc/', { params }).then((r) => r.data),
  })
  const rows = (data?.rows ?? []).filter((r) => !cls || r.abc === cls)
  const counts = (data?.rows ?? []).reduce<Record<string, number>>((m, r) => ({ ...m, [r.abc]: (m[r.abc] ?? 0) + 1 }), {})
  const showProfit = can('report.profit')

  return (
    <Page title="ABC tahlil va qotib qolgan tovarlar" card={false}>
      <Card variant="borderless" style={{ marginBottom: 16 }}>
        <Toolbar>
          <RangePicker value={range} onChange={setRange} />
          <Select
            allowClear
            placeholder="Guruh"
            style={{ width: 160 }}
            onChange={setCls}
            options={['A', 'B', 'C'].map((g) => ({ value: g, label: `${g} guruh (${counts[g] ?? 0})` }))}
          />
          <Typography.Text type="secondary">A — tushumning 80%, B — keyingi 15%, C — qolgan 5%</Typography.Text>
        </Toolbar>
        <Table<AbcRow>
          rowKey="id"
          size="small"
          loading={isFetching}
          dataSource={rows}
          pagination={{ pageSize: 50, hideOnSinglePage: true }}
          scroll={{ x: 'max-content' }}
          columns={[
            { title: 'Guruh', dataIndex: 'abc', render: (v: 'A' | 'B' | 'C') => <Tag color={ABC_COLOR[v]}>{v}</Tag> },
            { title: 'Tovar', dataIndex: 'name', render: (v, r) => <Link to={`/catalog/products/${r.id}`}>{v}</Link> },
            { title: 'Sotilgan', dataIndex: 'quantity', align: 'right', render: (v) => <Qty value={v} /> },
            { title: 'Tushum', dataIndex: 'revenue', align: 'right', render: (v) => <Money value={v} strong /> },
            { title: 'Ulush', dataIndex: 'share_percent', align: 'right', render: (v) => `${fmtNum(v)}%` },
            { title: 'Jamlanma', dataIndex: 'cumulative_percent', align: 'right', render: (v) => `${fmtNum(v)}%` },
            ...(showProfit
              ? [
                  { title: 'Foyda', dataIndex: 'profit', align: 'right' as const, render: (v: string) => <Money value={v} /> },
                  { title: 'Marja', dataIndex: 'margin_percent', align: 'right' as const, render: (v: string) => `${fmtNum(v)}%` },
                ]
              : []),
          ]}
        />
      </Card>
      <Row>
        <Col span={24}>
          <Card
            variant="borderless"
            title="Qotib qolgan tovarlar"
            extra={
              <Space>
                <span>Sotuvsiz kunlar:</span>
                <InputNumber min={1} max={3650} value={deadDays} onChange={(v) => setDeadDays(num(v) || 30)} style={{ width: 90 }} />
              </Space>
            }
          >
            <Table<Dead>
              rowKey="id"
              size="small"
              loading={isFetching}
              dataSource={data?.dead_stock ?? []}
              pagination={{ pageSize: 20, hideOnSinglePage: true }}
              columns={[
                { title: 'Tovar', dataIndex: 'name', render: (v, r) => <Link to={`/catalog/products/${r.id}`}>{v}</Link> },
                { title: 'Qoldiq', dataIndex: 'stock_quantity', align: 'right', render: (v) => <Qty value={v} /> },
                { title: 'Oxirgi sotuv', dataIndex: 'last_sale', render: (v) => (v ? fmtDateTime(v) : <Tag>Hech qachon</Tag>) },
              ]}
            />
          </Card>
        </Col>
      </Row>
    </Page>
  )
}
