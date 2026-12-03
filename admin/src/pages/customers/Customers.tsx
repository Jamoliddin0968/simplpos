import { DollarOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Tag } from 'antd'
import dayjs from 'dayjs'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../../api/client'
import type { Customer, PriceType } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag, Money } from '../../components/display'
import { BoolSelect, RefSelect } from '../../components/inputs'
import { PaymentModal } from '../../components/shared'
import { fb } from '../../lib/feedback'
import { fmtDate, num } from '../../lib/format'
import { CustomerFormFields, customerFromForm, customerToForm } from './customerForm'

export default function Customers() {
  const { can } = useAuth()
  const qc = useQueryClient()
  const [paying, setPaying] = useState<Customer | null>(null)
  return (
    <>
      <CrudPage<Customer>
        title="Mijozlar"
        entity="Mijoz"
        url="customers/"
        writePerm="customer.manage"
        searchable
        modalWidth={640}
        tableOptions={{ urlFilters: ['has_debt', 'overdue'], ordering: 'full_name' }}
        filters={(t) => (
          <>
            <BoolSelect placeholder="Qarz" yes="Qarzdorlar" no="Qarzi yo'q" value={t.filters.has_debt} onChange={(v) => t.setFilter('has_debt', v)} />
            <BoolSelect
              placeholder="Muddat"
              yes="Muddati o'tgan"
              no="Hammasi"
              value={t.filters.overdue}
              onChange={(v) => t.setFilter('overdue', v === 'true' ? v : undefined)}
            />
            <RefSelect<PriceType> url="price-types/" allowClear placeholder="Narx turi" getLabel={(p) => p.name} onChange={(v) => t.setFilter('price_type', v)} />
            <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
          </>
        )}
        columns={[
          {
            title: 'F.I.Sh.',
            dataIndex: 'full_name',
            key: 'full_name',
            sorter: true,
            render: (v, r) => <Link to={`/customers/list/${r.id}`}>{v}</Link>,
          },
          { title: 'Telefon', dataIndex: 'phone' },
          { title: 'Narx turi', dataIndex: 'price_type_name', render: (v) => v ?? 'Standart' },
          { title: 'Qarz', dataIndex: 'debt_balance', key: 'debt_balance', sorter: true, align: 'right', render: (v) => <Money value={v} colored strong /> },
          { title: 'Limit', dataIndex: 'debt_limit', align: 'right', render: (v) => (v === null ? 'Cheklovsiz' : <Money value={v} />) },
          {
            title: "Muddati o'tgan",
            dataIndex: 'overdue_amount',
            align: 'right',
            render: (v) => (num(v) > 0 ? <Tag color="red">{<Money value={v} />}</Tag> : '—'),
          },
          {
            title: 'Eng yaqin muddat',
            dataIndex: 'nearest_due_date',
            key: 'nearest_due_date',
            sorter: true,
            render: (v) => (v ? <Tag color={dayjs(v).isBefore(dayjs(), 'day') ? 'red' : 'default'}>{fmtDate(v)}</Tag> : '—'),
          },
          { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
        ]}
        rowActions={(r) =>
          can('customer.payment') &&
          num(r.debt_balance) > 0 && (
            <Button size="small" icon={<DollarOutlined />} onClick={() => setPaying(r)}>
              Qarz to'lovi
            </Button>
          )
        }
        initialValues={{ is_active: true, sms_enabled: true }}
        toForm={customerToForm}
        fromForm={customerFromForm}
        form={() => <CustomerFormFields />}
      />
      <PaymentModal
        open={!!paying}
        title={`Qarz to'lovi: ${paying?.full_name ?? ''}`}
        debt={paying?.debt_balance}
        onClose={() => setPaying(null)}
        onSubmit={async (v) => {
          await api.post(`customers/${paying!.id}/pay/`, { ...v, shift: v.shift ?? null, note: v.note ?? '' })
          fb.message.success("To'lov qabul qilindi")
          await qc.invalidateQueries()
        }}
      />
    </>
  )
}
