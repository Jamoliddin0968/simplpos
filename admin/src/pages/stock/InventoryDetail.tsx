import { CheckOutlined, PlayCircleOutlined, SaveOutlined, StopOutlined } from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Alert, Button, Card, Col, Descriptions, InputNumber, Popconfirm, Row, Space, Spin, Table, Typography } from 'antd'
import { useState } from 'react'
import { useParams } from 'react-router-dom'
import { api } from '../../api/client'
import type { Inventory, InventoryItem } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money, Qty, StatCard, StatusTag } from '../../components/display'
import { SearchBox } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fb, run } from '../../lib/feedback'
import { fmtDate, fmtDateTime, fmtQty, num } from '../../lib/format'

export default function InventoryDetail() {
  const { id } = useParams()
  const qc = useQueryClient()
  const { can } = useAuth()
  const showCost = can('stock.view_cost')
  const { data: inv, isLoading } = useQuery({
    queryKey: ['inventories/', id],
    queryFn: () => api.get<Inventory>(`inventories/${id}/`).then((r) => r.data),
  })
  const t = useTable<InventoryItem>(`inventories/${id}/items/`, { pageSize: 50, enabled: !!inv && inv.status !== 'draft' })
  const [edits, setEdits] = useState<Record<number, string | null>>({})
  const [busy, setBusy] = useState(false)
  const dirty = Object.keys(edits).length

  const refresh = () => qc.invalidateQueries()

  const saveEdits = async () => {
    if (!dirty) return true
    const payload = Object.entries(edits).map(([k, v]) => ({ id: Number(k), actual_quantity: v ?? null }))
    const ok = await run(() => api.post(`inventories/${id}/items/`, payload), `${payload.length} ta qator saqlandi`)
    if (ok) {
      setEdits({})
      await refresh()
    }
    return ok
  }

  const action = async (name: 'start' | 'complete' | 'cancel', msg: string) => {
    setBusy(true)
    try {
      if (name === 'complete' && !(await saveEdits())) return
      const ok = await run(() => api.post(`inventories/${id}/${name}/`), msg)
      if (ok) await refresh()
    } finally {
      setBusy(false)
    }
  }

  if (isLoading || !inv) return <Spin size="large" style={{ display: 'block', marginTop: 80 }} />
  const counting = inv.status === 'counting'

  const valueOf = (r: InventoryItem) => (r.id in edits ? edits[r.id] : r.actual_quantity)
  const diffOf = (r: InventoryItem) => {
    if (r.difference !== null && !counting) return num(r.difference)
    const v = valueOf(r)
    return v === null || v === undefined || v === '' ? null : num(v) - num(r.expected_quantity)
  }

  return (
    <Page
      title={`Inventarizatsiya ${inv.number}`}
      back="/stock/inventories"
      card={false}
      extra={
        <>
          {inv.status === 'draft' && (
            <Button type="primary" icon={<PlayCircleOutlined />} loading={busy} onClick={() => action('start', 'Sanash boshlandi')}>
              Sanashni boshlash
            </Button>
          )}
          {counting && (
            <>
              <Button icon={<SaveOutlined />} disabled={!dirty} onClick={saveEdits}>
                Saqlash {dirty ? `(${dirty})` : ''}
              </Button>
              <Popconfirm
                title="Inventarizatsiyani yakunlash"
                description="Farqlar omborga yoziladi. Sanalmagan qatorlar hisobga olinmaydi. Davom etilsinmi?"
                okText="Yakunlash"
                cancelText="Yo'q"
                onConfirm={() => action('complete', 'Inventarizatsiya yakunlandi')}
              >
                <Button type="primary" icon={<CheckOutlined />} loading={busy}>
                  Yakunlash
                </Button>
              </Popconfirm>
            </>
          )}
          {(inv.status === 'draft' || counting) && (
            <Popconfirm title="Bekor qilinsinmi?" okText="Ha" cancelText="Yo'q" onConfirm={() => action('cancel', 'Bekor qilindi')}>
              <Button danger icon={<StopOutlined />}>
                Bekor qilish
              </Button>
            </Popconfirm>
          )}
        </>
      }
    >
      <Row gutter={[16, 16]} style={{ marginBottom: 16 }}>
        <Col xs={24} lg={showCost ? 12 : 24}>
          <Card variant="borderless" style={{ height: '100%' }}>
            <Descriptions column={2} size="small">
              <Descriptions.Item label="Holati">
                <StatusTag status={inv.status} />
              </Descriptions.Item>
              <Descriptions.Item label="Kategoriya">{inv.category_name ?? "To'liq"}</Descriptions.Item>
              <Descriptions.Item label="Javobgar">{inv.responsible_user_name}</Descriptions.Item>
              <Descriptions.Item label="Qatorlar">{inv.items_count}</Descriptions.Item>
              <Descriptions.Item label="Boshlangan">{fmtDateTime(inv.started_at)}</Descriptions.Item>
              <Descriptions.Item label="Yakunlangan">{fmtDateTime(inv.completed_at)}</Descriptions.Item>
              {inv.note && <Descriptions.Item label="Izoh">{inv.note}</Descriptions.Item>}
            </Descriptions>
          </Card>
        </Col>
        {showCost && (
          <>
            <Col xs={12} lg={6}>
              <StatCard title="Kamomad summasi" value={inv.shortage_amount} money color="#cf1322" />
            </Col>
            <Col xs={12} lg={6}>
              <StatCard title="Ortiqcha summasi" value={inv.surplus_amount} money color="#389e0d" />
            </Col>
          </>
        )}
      </Row>
      <Card variant="borderless">
        {inv.status === 'draft' ? (
          <Alert
            type="info"
            showIcon
            message="Sanashni boshlang"
            description="Boshlanganda tanlangan tovarlarning joriy qoldig'i (kutilgan miqdor) qayd etiladi. Muddatli tovarlar partiya bo'yicha sanaladi."
          />
        ) : (
          <>
            <Toolbar>
              <SearchBox onSearch={t.setSearch} placeholder="Tovar nomi" />
              {counting && (
                <Typography.Text type="secondary">
                  Haqiqiy miqdorni kiriting va "Saqlash"ni bosing. Bo'sh qator — sanalmagan.
                </Typography.Text>
              )}
            </Toolbar>
            <Table<InventoryItem>
              {...t.tableProps}
              columns={[
                { title: 'Tovar', dataIndex: 'product_name' },
                { title: 'Partiya muddati', dataIndex: 'batch_expiry', render: (v, r) => (r.batch ? fmtDate(v) : '—') },
                { title: 'Kutilgan', dataIndex: 'expected_quantity', align: 'right', render: (v) => <Qty value={v} /> },
                {
                  title: 'Haqiqiy',
                  dataIndex: 'actual_quantity',
                  width: 160,
                  render: (_, r) =>
                    counting ? (
                      <InputNumber<string>
                        stringMode
                        min="0"
                        style={{ width: 140 }}
                        value={valueOf(r) ?? undefined}
                        status={r.id in edits ? 'warning' : undefined}
                        onChange={(v) => setEdits((e) => ({ ...e, [r.id]: v === null || v === '' ? null : v }))}
                        onPressEnter={() => saveEdits()}
                      />
                    ) : (
                      <Qty value={r.actual_quantity} />
                    ),
                },
                {
                  title: 'Farq',
                  align: 'right',
                  render: (_, r) => {
                    const d = diffOf(r)
                    if (d === null) return <Typography.Text type="secondary">—</Typography.Text>
                    return (
                      <Typography.Text type={d < 0 ? 'danger' : d > 0 ? 'success' : undefined} strong={d !== 0}>
                        {d > 0 ? '+' : ''}
                        {fmtQty(d)}
                      </Typography.Text>
                    )
                  },
                },
                ...(showCost
                  ? [
                      { title: 'Tannarx', dataIndex: 'cost_price', align: 'right' as const, render: (v: string) => <Money value={v} /> },
                      {
                        title: 'Farq summasi',
                        align: 'right' as const,
                        render: (_: unknown, r: InventoryItem) => {
                          if (r.difference_amount !== null && !counting) return <Money value={r.difference_amount} />
                          const d = diffOf(r)
                          return d === null ? '—' : <Money value={d * num(r.cost_price)} />
                        },
                      },
                    ]
                  : []),
              ]}
            />
            {dirty > 0 && (
              <Space style={{ marginTop: 8 }}>
                <Typography.Text type="warning">{dirty} ta saqlanmagan o'zgarish bor.</Typography.Text>
                <Button size="small" onClick={() => { setEdits({}); fb.message.info("O'zgarishlar bekor qilindi") }}>
                  Bekor qilish
                </Button>
              </Space>
            )}
          </>
        )}
      </Card>
    </Page>
  )
}
