import { useQuery } from '@tanstack/react-query'
import { Alert, Card, Col, Empty, List, Row, Spin, Tag, Typography } from 'antd'
import dayjs from 'dayjs'
import { useNavigate } from 'react-router-dom'
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { api } from '../api/client'
import { useAuth } from '../auth/AuthContext'
import { StatCard } from '../components/display'
import { Page } from '../components/Page'
import { fmtDateTime, fmtMoney, fmtNum, num } from '../lib/format'

// Pul qiymatlari API'dan satr ("12000.00") bo'lib keladi — hisob/grafik uchun num() orqali
interface Dashboard {
  today: { total: string; count: number }
  month: { total: string; count: number }
  today_gross_profit?: string
  debtors_total: string
  debtors_count: number
  overdue_count: number
  low_stock_count: number
  expiring_count: number
  open_shifts: { id: number; cash_register__name: string; opened_at: string }[]
  chart: { date: string; total: string; count: number }[]
}

export default function Dashboard() {
  const { can, user } = useAuth()
  const navigate = useNavigate()
  const allowed = can('report.sales')
  const { data, isLoading, error } = useQuery({
    queryKey: ['reports/dashboard/'],
    queryFn: () => api.get<Dashboard>('reports/dashboard/').then((r) => r.data),
    enabled: allowed,
  })

  if (!allowed)
    return (
      <Page title="Bosh sahifa">
        <Typography.Title level={4}>Xush kelibsiz, {user?.full_name || user?.username}!</Typography.Title>
        <Typography.Text type="secondary">Chap menyudan kerakli bo'limni tanlang.</Typography.Text>
      </Page>
    )
  if (isLoading) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />
  if (error || !data) return <Alert type="error" message="Dashboard ma'lumotlarini yuklab bo'lmadi" />

  const chart = data.chart.map((c) => ({ ...c, label: dayjs(c.date).format('DD.MM'), total: num(c.total) }))

  return (
    <Page title="Bosh sahifa" card={false}>
      <Row gutter={[16, 16]}>
        <Col xs={24} sm={12} lg={6}>
          <StatCard title="Bugungi savdo" value={data.today.total} money extra={<Tag>{data.today.count} ta chek</Tag>} />
        </Col>
        <Col xs={24} sm={12} lg={6}>
          <StatCard title="Oy boshidan savdo" value={data.month.total} money extra={<Tag>{data.month.count} ta chek</Tag>} />
        </Col>
        {data.today_gross_profit !== undefined && (
          <Col xs={24} sm={12} lg={6}>
            <StatCard title="Bugungi yalpi foyda" value={data.today_gross_profit} money color="#389e0d" />
          </Col>
        )}
        <Col xs={24} sm={12} lg={6}>
          <StatCard
            title="Qarzdorlar"
            value={data.debtors_total}
            money
            color="#cf1322"
            extra={<Tag color="red">{data.debtors_count} ta mijoz</Tag>}
            onClick={() => navigate('/customers/list?has_debt=true')}
          />
        </Col>
        <Col xs={24} sm={8}>
          <StatCard
            title="Muddati o'tgan nasiya cheklari"
            value={data.overdue_count}
            suffix="ta"
            color={data.overdue_count ? '#cf1322' : undefined}
            onClick={() => navigate('/sales/list?overdue=true')}
          />
        </Col>
        <Col xs={24} sm={8}>
          <StatCard
            title="Kam qolgan tovarlar"
            value={data.low_stock_count}
            suffix="ta"
            color={data.low_stock_count ? '#d46b08' : undefined}
            onClick={() => navigate('/catalog/products?low_stock=true')}
          />
        </Col>
        <Col xs={24} sm={8}>
          <StatCard
            title="Muddati yaqin partiyalar"
            value={data.expiring_count}
            suffix="ta"
            color={data.expiring_count ? '#d46b08' : undefined}
            onClick={() => navigate('/stock/batches?expiring=true')}
          />
        </Col>
        <Col xs={24} lg={16}>
          <Card variant="borderless" title="Oxirgi 30 kunlik savdo">
            <ResponsiveContainer width="100%" height={300}>
              <BarChart data={chart} margin={{ left: 10, right: 10 }}>
                <CartesianGrid strokeDasharray="3 3" vertical={false} />
                <XAxis dataKey="label" tick={{ fontSize: 11 }} />
                <YAxis tickFormatter={(v) => fmtNum(num(v) / 1000, 0) + 'k'} tick={{ fontSize: 11 }} width={60} />
                <Tooltip
                  formatter={(v) => [fmtMoney(v), 'Savdo']}
                  labelFormatter={(l, p) => `${l} — ${p?.[0]?.payload?.count ?? 0} ta chek`}
                />
                <Bar dataKey="total" fill="#1677ff" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </Card>
        </Col>
        <Col xs={24} lg={8}>
          <Card
            variant="borderless"
            title="Ochiq smenalar"
            extra={can('report.cashier') && <a onClick={() => navigate('/cash/shifts')}>Barchasi</a>}
          >
            {data.open_shifts.length ? (
              <List
                dataSource={data.open_shifts}
                renderItem={(s) => (
                  <List.Item>
                    <List.Item.Meta
                      title={`${s.cash_register__name} — smena #${s.id}`}
                      description={`Ochilgan: ${fmtDateTime(s.opened_at)}`}
                    />
                    <Tag color="processing">Ochiq</Tag>
                  </List.Item>
                )}
              />
            ) : (
              <Empty description="Ochiq smena yo'q" />
            )}
          </Card>
        </Col>
      </Row>
    </Page>
  )
}
