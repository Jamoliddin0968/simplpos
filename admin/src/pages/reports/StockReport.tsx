import { useQuery } from '@tanstack/react-query'
import { Card, Col, Row, Table, Tabs } from 'antd'
import { Link } from 'react-router-dom'
import { api } from '../../api/client'
import { useAuth } from '../../auth/AuthContext'
import { DaysLeftTag, Money, Qty, StatCard } from '../../components/display'
import { Page } from '../../components/Page'
import { fmtDate } from '../../lib/format'

// Pul/miqdor API'dan satr bo'lib keladi ("12000.00", "1.000").
// Tannarxdagi qiymatlar `stock.view_cost` ruxsati bo'lmasa null keladi
interface StockReportData {
  total_value: string | null
  products_in_stock: number
  by_category: { product__category__name: string | null; value: string | null; items: number }[]
  low_stock: { id: number; name: string; stock_quantity: string; min_stock: string }[]
  expiring: {
    batch_id: number
    product_id: number
    product: string
    expiry_date: string
    days_left: number
    remaining_quantity: string
    value: string | null
  }[]
}

export default function StockReport() {
  const { can } = useAuth()
  const showCost = can('stock.view_cost')
  const { data, isFetching } = useQuery({
    queryKey: ['reports/stock/'],
    queryFn: () => api.get<StockReportData>('reports/stock/').then((r) => r.data),
  })
  return (
    <Page title="Ombor hisoboti" card={false}>
      <Row gutter={[16, 16]} style={{ marginBottom: 16 }}>
        {showCost && (
          <Col xs={12} md={6}>
            <StatCard title="Ombor qiymati (tannarxda)" value={data?.total_value} money />
          </Col>
        )}
        <Col xs={12} md={6}>
          <StatCard title="Omborda bor tovarlar" value={data?.products_in_stock} suffix="ta" />
        </Col>
        <Col xs={12} md={6}>
          <StatCard title="Kam qolgan" value={data?.low_stock.length} suffix="ta" color="#d46b08" />
        </Col>
        <Col xs={12} md={6}>
          <StatCard title="Muddati yaqin partiyalar" value={data?.expiring.length} suffix="ta" color="#cf1322" />
        </Col>
      </Row>
      <Card variant="borderless">
        <Tabs
          items={[
            {
              key: 'cat',
              label: showCost ? "Kategoriya bo'yicha qiymat" : "Kategoriyalar",
              children: (
                <Table
                  rowKey={(r) => r.product__category__name ?? '—'}
                  size="small"
                  loading={isFetching}
                  dataSource={data?.by_category ?? []}
                  pagination={false}
                  columns={[
                    { title: 'Kategoriya', dataIndex: 'product__category__name', render: (v) => v ?? 'Kategoriyasiz' },
                    { title: 'Tovarlar', dataIndex: 'items', align: 'right' },
                    ...(showCost
                      ? [{ title: 'Qiymat', dataIndex: 'value', align: 'right' as const, render: (v: string | null) => <Money value={v} strong /> }]
                      : []),
                  ]}
                />
              ),
            },
            {
              key: 'low',
              label: `Kam qolgan (${data?.low_stock.length ?? 0})`,
              children: (
                <Table
                  rowKey="id"
                  size="small"
                  loading={isFetching}
                  dataSource={data?.low_stock ?? []}
                  pagination={{ pageSize: 50, hideOnSinglePage: true }}
                  columns={[
                    { title: 'Tovar', dataIndex: 'name', render: (v, r) => <Link to={`/catalog/products/${r.id}`}>{v}</Link> },
                    { title: 'Qoldiq', dataIndex: 'stock_quantity', align: 'right', render: (v) => <Qty value={v} /> },
                    { title: 'Minimal', dataIndex: 'min_stock', align: 'right', render: (v) => <Qty value={v} /> },
                  ]}
                />
              ),
            },
            {
              key: 'exp',
              label: `Muddati yaqin / o'tgan (${data?.expiring.length ?? 0})`,
              children: (
                <Table
                  rowKey="batch_id"
                  size="small"
                  loading={isFetching}
                  dataSource={data?.expiring ?? []}
                  pagination={{ pageSize: 50, hideOnSinglePage: true }}
                  columns={[
                    { title: 'Tovar', dataIndex: 'product', render: (v, r) => <Link to={`/catalog/products/${r.product_id}`}>{v}</Link> },
                    { title: 'Partiya', dataIndex: 'batch_id', render: (v) => `#${v}` },
                    { title: 'Muddat', dataIndex: 'expiry_date', render: fmtDate },
                    { title: 'Qolgan kun', dataIndex: 'days_left', render: (v) => <DaysLeftTag days={v} /> },
                    { title: 'Qoldiq', dataIndex: 'remaining_quantity', align: 'right', render: (v) => <Qty value={v} /> },
                    ...(showCost
                      ? [{ title: 'Qiymat', dataIndex: 'value', align: 'right' as const, render: (v: string | null) => <Money value={v} /> }]
                      : []),
                  ]}
                />
              ),
            },
          ]}
        />
      </Card>
    </Page>
  )
}
