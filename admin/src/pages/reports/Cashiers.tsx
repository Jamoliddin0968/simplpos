import { useQuery } from '@tanstack/react-query'
import { Table } from 'antd'
import { api } from '../../api/client'
import { Money } from '../../components/display'
import { Page, Toolbar } from '../../components/Page'
import { num, toApiDate } from '../../lib/format'
import { RangePicker, useRange } from './Profit'

interface Row {
  cashier_id: number
  cashier: string
  sales_count: number
  // Pul qiymatlari API'dan satr ("12000.00"): yig'ish/tartiblash num() orqali
  sales_total: string
  discount_total: string
  average_check: string
  cancelled_count: number
  returns_total: string
}

export default function Cashiers() {
  const [range, setRange] = useRange()
  const params = { date_from: toApiDate(range[0]), date_to: toApiDate(range[1]) }
  const { data, isFetching } = useQuery({
    queryKey: ['reports/cashiers/', params],
    queryFn: () => api.get<{ rows: Row[] }>('reports/cashiers/', { params }).then((r) => r.data),
  })
  return (
    <Page title="Kassirlar bo'yicha hisobot">
      <Toolbar>
        <RangePicker value={range} onChange={setRange} />
      </Toolbar>
      <Table<Row>
        rowKey="cashier_id"
        loading={isFetching}
        dataSource={data?.rows ?? []}
        pagination={false}
        scroll={{ x: 'max-content' }}
        columns={[
          { title: 'Kassir', dataIndex: 'cashier' },
          { title: 'Cheklar', dataIndex: 'sales_count', align: 'right', sorter: (a, b) => a.sales_count - b.sales_count },
          { title: 'Savdo summasi', dataIndex: 'sales_total', align: 'right', sorter: (a, b) => num(a.sales_total) - num(b.sales_total), render: (v) => <Money value={v} strong /> },
          { title: "O'rtacha chek", dataIndex: 'average_check', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Chegirmalar', dataIndex: 'discount_total', align: 'right', render: (v) => <Money value={v} /> },
          { title: 'Bekor qilingan', dataIndex: 'cancelled_count', align: 'right' },
          { title: 'Qaytarishlar', dataIndex: 'returns_total', align: 'right', render: (v) => <Money value={v} /> },
        ]}
        summary={(rows) => (
          <Table.Summary.Row>
            <Table.Summary.Cell index={0}>
              <b>Jami</b>
            </Table.Summary.Cell>
            <Table.Summary.Cell index={1} align="right">
              {rows.reduce((s, r) => s + r.sales_count, 0)}
            </Table.Summary.Cell>
            <Table.Summary.Cell index={2} align="right">
              <Money value={rows.reduce((s, r) => s + num(r.sales_total), 0)} strong />
            </Table.Summary.Cell>
            <Table.Summary.Cell index={3} />
            <Table.Summary.Cell index={4} align="right">
              <Money value={rows.reduce((s, r) => s + num(r.discount_total), 0)} />
            </Table.Summary.Cell>
            <Table.Summary.Cell index={5} align="right">
              {rows.reduce((s, r) => s + r.cancelled_count, 0)}
            </Table.Summary.Cell>
            <Table.Summary.Cell index={6} align="right">
              <Money value={rows.reduce((s, r) => s + num(r.returns_total), 0)} />
            </Table.Summary.Cell>
          </Table.Summary.Row>
        )}
      />
    </Page>
  )
}
