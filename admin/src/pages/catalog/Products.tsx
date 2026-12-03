import { HistoryOutlined, PlusOutlined } from '@ant-design/icons'
import { Button, Space, Table, Tag, Tooltip, Typography } from 'antd'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import type { Category, ProductListItem } from '../../api/types'
import { Can, useAuth } from '../../auth/AuthContext'
import { ActiveTag, Money, Qty } from '../../components/display'
import { BoolSelect, RefSelect, SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { PriceHistoryDrawer } from './PriceHistoryDrawer'

export default function Products() {
  const navigate = useNavigate()
  const { can } = useAuth()
  const t = useTable<ProductListItem>('products/', {
    urlFilters: ['low_stock', 'in_stock', 'category', 'is_active'],
    ordering: 'name',
  })
  const [history, setHistory] = useState<ProductListItem | null>(null)

  return (
    <Page
      title="Tovarlar"
      extra={
        <Can perm="product.manage">
          <Button type="primary" icon={<PlusOutlined />} onClick={() => navigate('/catalog/products/new')}>
            Yangi tovar
          </Button>
        </Can>
      }
    >
      <Toolbar>
        <SearchBox onSearch={t.setSearch} placeholder="Nomi, SKU, PLU yoki shtrix-kod" width={300} />
        <RefSelect<Category>
          url="categories/"
          allowClear
          placeholder="Kategoriya"
          getLabel={(c) => c.name}
          value={t.filters.category ? Number(t.filters.category) : undefined}
          onChange={(v) => t.setFilter('category', v)}
        />
        <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
        <BoolSelect placeholder="Kam qolgan" yes="Kam qolganlar" no="Hammasi" value={t.filters.low_stock} onChange={(v) => t.setFilter('low_stock', v === 'true' ? v : undefined)} width={170} />
        <BoolSelect placeholder="Qoldiq" yes="Omborda bor" no="Omborda yo'q" value={t.filters.in_stock} onChange={(v) => t.setFilter('in_stock', v)} />
      </Toolbar>
      <Table<ProductListItem>
        {...t.tableProps}
        rowClassName={(r) => (r.is_low ? 'row-low' : '')}
        onRow={(r) => ({ onDoubleClick: () => navigate(`/catalog/products/${r.id}`) })}
        columns={[
          {
            title: 'Nomi',
            dataIndex: 'name',
            key: 'name',
            sorter: true,
            render: (v, r) => (
              <Space direction="vertical" size={0}>
                <Link to={`/catalog/products/${r.id}`}>{v}</Link>
                <Space size={4} wrap>
                  {r.is_weighted && <Tag color="purple">Tarozi · PLU {r.plu_code}</Tag>}
                  {r.track_expiry && <Tag color="cyan">Muddatli</Tag>}
                  {r.requires_marking && <Tag color="geekblue">Markirovka</Tag>}
                </Space>
              </Space>
            ),
          },
          { title: 'Shtrix-kod', dataIndex: 'barcode', render: (v) => v ?? '—' },
          { title: 'SKU', dataIndex: 'sku', render: (v) => v ?? '—' },
          { title: 'Kategoriya', dataIndex: 'category_name', render: (v) => v ?? '—' },
          {
            title: 'Qoldiq',
            dataIndex: 'stock_quantity',
            key: 'stock_quantity',
            sorter: true,
            align: 'right',
            render: (v, r) => (
              <Space>
                <Qty value={v} unit={r.unit_name} />
                {r.is_low && (
                  <Tooltip title={`Minimal qoldiq: ${r.min_stock}`}>
                    <Tag color="orange">Kam</Tag>
                  </Tooltip>
                )}
              </Space>
            ),
          },
          { title: 'Chakana narx', dataIndex: 'retail_price', align: 'right', render: (v) => <Money value={v} /> },
          ...(can('stock.view_cost')
            ? [{ title: 'Oxirgi tannarx', dataIndex: 'last_cost_price', align: 'right' as const, render: (v: string) => <Money value={v} /> }]
            : []),
          { title: 'QQS', dataIndex: 'vat_percent', render: (v) => `${Number(v)}%` },
          { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
          {
            key: 'actions',
            fixed: 'right',
            render: (_, r) => (
              <Tooltip title="Narx tarixi">
                <Button size="small" icon={<HistoryOutlined />} onClick={() => setHistory(r)} />
              </Tooltip>
            ),
          },
        ]}
      />
      <Typography.Text type="secondary">Qatorni ikki marta bosib tahrirlashga o'tish mumkin.</Typography.Text>
      <PriceHistoryDrawer product={history} onClose={() => setHistory(null)} />
    </Page>
  )
}
