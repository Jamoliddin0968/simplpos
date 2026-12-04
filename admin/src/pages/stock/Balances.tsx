import { Card, Col, Row, Segmented, Space, Table, Tag, Typography } from 'antd'
import { Link } from 'react-router-dom'
import type { Page as PageData } from '../../api/client'
import type { Category, Dec } from '../../api/types'
import { Money, Qty, StatCard } from '../../components/display'
import { RefSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtQty, num } from '../../lib/format'

interface BalanceRow {
  id: number
  name: string
  sku: string | null
  category_name: string | null
  unit: string
  stock_quantity: Dec
  min_stock: Dec
  is_low: boolean
  retail_price: Dec | null
  retail_value: Dec
  /** `stock.view_cost` ruxsati bo'lmasa null */
  cost_value: Dec | null
}

interface BalanceSummary {
  products: number
  in_stock: number
  out_of_stock: number
  low_stock: number
  retail_value: Dec
  cost_value: Dec | null
  by_unit: { unit: string; quantity: Dec; products: number }[]
}

type Mode = 'all' | 'in_stock' | 'low'

/** Ombordagi barcha tovarlarning umumiy qoldig'i (partiyalar yig'indisi) va jami ko'rsatkichlar. */
export default function Balances() {
  const t = useTable<BalanceRow>('reports/stock-balances/', { filters: { in_stock: 1 }, pageSize: 50 })
  const summary = (t.query.data as (PageData<BalanceRow> & { summary?: BalanceSummary }) | undefined)?.summary
  const showCost = summary ? summary.cost_value !== null : false
  const mode: Mode = t.filters.low ? 'low' : t.filters.in_stock ? 'in_stock' : 'all'

  const setMode = (m: Mode) =>
    t.setFilters({ in_stock: m === 'in_stock' ? 1 : undefined, low: m === 'low' ? 1 : undefined })

  return (
    <Page title="Ombordagi qoldiqlar" card={false}>
      <Row gutter={[16, 16]} style={{ marginBottom: 16 }}>
        <Col xs={12} lg={6}>
          <StatCard
            title="Tovarlar"
            value={summary?.products}
            suffix="ta"
            extra={
              summary && (
                <Typography.Text type="secondary">
                  qoldig'i bor: {summary.in_stock} · tugagan: {summary.out_of_stock}
                </Typography.Text>
              )
            }
          />
        </Col>
        <Col xs={12} lg={6}>
          <StatCard title="Sotuv narxida jami qiymat" value={summary?.retail_value} money color="#1677ff" />
        </Col>
        {showCost && (
          <Col xs={12} lg={6}>
            <StatCard
              title="Tannarxda jami qiymat"
              value={summary?.cost_value}
              money
              extra={
                summary && (
                  <Typography.Text type="secondary">
                    kutilgan foyda: <Money value={num(summary.retail_value) - num(summary.cost_value)} />
                  </Typography.Text>
                )
              }
            />
          </Col>
        )}
        <Col xs={12} lg={6}>
          <StatCard
            title="Kam qolgan"
            value={summary?.low_stock}
            suffix="ta"
            color="#d46b08"
            onClick={() => setMode('low')}
          />
        </Col>
      </Row>

      {!!summary?.by_unit.length && (
        <Card variant="borderless" size="small" style={{ marginBottom: 16 }}>
          <Space wrap size={[8, 8]}>
            <Typography.Text type="secondary">Jami miqdor:</Typography.Text>
            {summary.by_unit.map((u) => (
              <Tag key={u.unit} color="blue" style={{ fontSize: 14, padding: '2px 10px' }}>
                {fmtQty(u.quantity)} {u.unit}
                <Typography.Text type="secondary" style={{ fontSize: 12 }}>
                  {' '}
                  ({u.products} tovar)
                </Typography.Text>
              </Tag>
            ))}
          </Space>
        </Card>
      )}

      <Card variant="borderless">
        <Toolbar>
          <SearchBox onSearch={t.setSearch} placeholder="Nomi, SKU yoki shtrix-kod" />
          <RefSelect<Category>
            url="categories/"
            allowClear
            placeholder="Kategoriya"
            style={{ width: 200 }}
            getLabel={(c) => c.name}
            onChange={(v) => t.setFilter('category', v)}
          />
          <Segmented<Mode>
            value={mode}
            onChange={setMode}
            options={[
              { value: 'in_stock', label: "Qoldig'i borlar" },
              { value: 'low', label: 'Kam qolganlar' },
              { value: 'all', label: 'Hammasi' },
            ]}
          />
        </Toolbar>
        <Table<BalanceRow>
          {...t.tableProps}
          columns={[
            {
              title: 'Tovar',
              dataIndex: 'name',
              sorter: true,
              render: (v, r) => (
                <Space direction="vertical" size={0}>
                  <Link to={`/catalog/products/${r.id}`}>{v}</Link>
                  {r.sku && <Typography.Text type="secondary" style={{ fontSize: 12 }}>{r.sku}</Typography.Text>}
                </Space>
              ),
            },
            { title: 'Kategoriya', dataIndex: 'category_name', render: (v) => v ?? '—' },
            {
              title: 'Qoldiq',
              dataIndex: 'stock_quantity',
              key: 'stock_quantity',
              align: 'right',
              sorter: true,
              render: (v, r) => (
                <Space size={4}>
                  {num(v) <= 0 ? (
                    <Tag color="red">tugagan</Tag>
                  ) : (
                    r.is_low && <Tag color="orange">kam</Tag>
                  )}
                  <Typography.Text strong>
                    <Qty value={v} /> {r.unit}
                  </Typography.Text>
                </Space>
              ),
            },
            {
              title: 'Minimal',
              dataIndex: 'min_stock',
              align: 'right',
              render: (v, r) => (num(v) > 0 ? `${fmtQty(v)} ${r.unit}` : '—'),
            },
            {
              title: 'Sotuv narxi',
              dataIndex: 'retail_price',
              align: 'right',
              render: (v) => (v === null ? '—' : <Money value={v} />),
            },
            {
              title: 'Sotuv narxida',
              dataIndex: 'retail_value',
              key: 'retail_value',
              align: 'right',
              sorter: true,
              render: (v) => <Money value={v} strong />,
            },
            ...(showCost
              ? [
                  {
                    title: 'Tannarxda',
                    dataIndex: 'cost_value',
                    key: 'cost_value',
                    align: 'right' as const,
                    sorter: true,
                    render: (v: Dec) => <Money value={v} />,
                  },
                ]
              : []),
          ]}
        />
      </Card>
    </Page>
  )
}
