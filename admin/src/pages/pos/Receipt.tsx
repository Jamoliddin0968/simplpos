import { useQuery } from '@tanstack/react-query'
import { createPortal } from 'react-dom'
import { api } from '../../api/client'
import type { Sale, StoreSettings } from '../../api/types'
import { fmtDateTime, fmtNum, fmtQty, num } from '../../lib/format'

export function useStore() {
  return useQuery({
    queryKey: ['settings/'],
    queryFn: () => api.get<StoreSettings>('settings/').then((r) => r.data),
    staleTime: 60_000,
  })
}

/** 80 mm chek. `printable` bo'lsa, faqat chop etishda ko'rinadigan nusxa ham chiqadi. */
export function Receipt({ sale, printable }: { sale: Sale; printable?: boolean }) {
  const { data: store } = useStore()
  const discount = num(sale.items_discount) + num(sale.receipt_discount)
  const change = sale.payments.reduce((s, p) => s + num(p.change_amount), 0)
  const body = (
    <div className="receipt">
      <div className="center bold big">{store?.name || "Do'kon"}</div>
      {store?.address && <div className="center">{store.address}</div>}
      {store?.phone && <div className="center">Tel: {store.phone}</div>}
      {store?.inn && <div className="center">STIR: {store.inn}</div>}
      {store?.receipt_header && <div className="center pre">{store.receipt_header}</div>}
      <div className="sep" />
      <div className="row">
        <span>Chek</span>
        <span>{sale.number}</span>
      </div>
      <div className="row">
        <span>Sana</span>
        <span>{fmtDateTime(sale.created_at)}</span>
      </div>
      <div className="row">
        <span>Kassir</span>
        <span>{sale.cashier_name}</span>
      </div>
      {sale.customer_name && (
        <div className="row">
          <span>Mijoz</span>
          <span>{sale.customer_name}</span>
        </div>
      )}
      <div className="sep" />
      {sale.items.map((it) => (
        <div key={it.id} className="item">
          <div>{it.product_name}{it.package_name !== 'dona' && it.package_name !== 'kg' ? ` (${it.package_name})` : ''}</div>
          <div className="row">
            <span>
              {fmtQty(it.quantity)} x {fmtNum(it.unit_price)}
            </span>
            <span>{fmtNum(it.total)}</span>
          </div>
          {num(it.discount_amount) > 0 && (
            <div className="row small">
              <span>{it.promotion_name ? `Aksiya: ${it.promotion_name}` : 'Chegirma'}</span>
              <span>-{fmtNum(it.discount_amount)}</span>
            </div>
          )}
        </div>
      ))}
      <div className="sep" />
      {discount > 0 && (
        <div className="row">
          <span>Chegirma</span>
          <span>-{fmtNum(discount)}</span>
        </div>
      )}
      <div className="row bold big">
        <span>JAMI</span>
        <span>{fmtNum(sale.total_amount)}</span>
      </div>
      {num(sale.vat_amount) > 0 && (
        <div className="row small">
          <span>shu jumladan QQS</span>
          <span>{fmtNum(sale.vat_amount)}</span>
        </div>
      )}
      {sale.payments.map((p) => (
        <div className="row" key={p.id}>
          <span>{p.payment_method_name}</span>
          <span>{fmtNum(p.received_amount ?? p.amount)}</span>
        </div>
      ))}
      {change > 0 && (
        <div className="row">
          <span>Qaytim</span>
          <span>{fmtNum(change)}</span>
        </div>
      )}
      {num(sale.debt_amount) > 0 && (
        <>
          <div className="row bold">
            <span>Nasiya</span>
            <span>{fmtNum(sale.debt_amount)}</span>
          </div>
          {sale.debt_due_date && (
            <div className="row small">
              <span>To'lov muddati</span>
              <span>{sale.debt_due_date.split('-').reverse().join('.')}</span>
            </div>
          )}
        </>
      )}
      <div className="sep" />
      <div className="center pre">{store?.receipt_footer || 'Xaridingiz uchun rahmat!'}</div>
    </div>
  )
  return (
    <>
      {body}
      {printable && createPortal(<div className="print-only">{body}</div>, document.body)}
    </>
  )
}
