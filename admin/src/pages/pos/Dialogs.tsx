import { Alert, AutoComplete, Button, Form, Input, InputNumber, type InputRef, List, Modal, Radio, Space, Table, Tag, Typography } from 'antd'
import { useEffect, useRef, useState } from 'react'
import { api, toArray } from '../../api/client'
import type { Customer, Product, ProductListItem, Sale, SaleReturn } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { MoneyInput, RemoteSelect } from '../../components/inputs'
import { PaymentMethodSelect } from '../../components/shared'
import { fb, showError } from '../../lib/feedback'
import { focusFirstField } from '../../lib/focus'
import { fmtMoney, fmtQty, num } from '../../lib/format'
import type { Approver, CartLine, PosCustomer, ScanResult } from './types'

/* ---------------- Tovar qidirish (F2) ---------------- */

export function ProductSearchDialog({
  open,
  onClose,
  onPick,
}: {
  open: boolean
  onClose: () => void
  onPick: (s: ScanResult, weighted: boolean) => void
}) {
  const [search, setSearch] = useState('')
  const [rows, setRows] = useState<ProductListItem[]>([])
  const [loading, setLoading] = useState(false)
  const [picked, setPicked] = useState<Product | null>(null)

  useEffect(() => {
    if (!open) {
      setSearch('')
      setPicked(null)
      return
    }
    const t = setTimeout(async () => {
      setLoading(true)
      try {
        const { data } = await api.get('products/', { params: { search: search || undefined, is_active: true, page_size: 30 } })
        setRows(toArray<ProductListItem>(data))
      } finally {
        setLoading(false)
      }
    }, 250)
    return () => clearTimeout(t)
  }, [search, open])

  const pickProduct = async (p: ProductListItem) => {
    try {
      const { data } = await api.get<Product>(`products/${p.id}/`)
      const pkgs = data.packages.filter((x) => x.is_active)
      if (pkgs.length === 1 || data.is_weighted) return addPackage(data, pkgs.find((x) => x.is_base) ?? pkgs[0])
      setPicked(data)
    } catch (e) {
      showError(e)
    }
  }

  const addPackage = (p: Product, pkg: Product['packages'][number]) => {
    // Aniq narxni backend hisoblaydi (quote); bu yerda faqat ko'rsatish uchun chakana narx
    const retail = pkg.prices.find((x) => num(x.min_quantity) <= 1)
    onPick(
      {
        product_id: p.id,
        product_name: p.name,
        package_id: pkg.id!,
        package_name: pkg.name,
        ratio: pkg.ratio,
        quantity: 1,
        unit_price: num(retail?.price),
        stock_quantity: p.stock_quantity,
        requires_marking: p.requires_marking,
      },
      p.is_weighted,
    )
    onClose()
  }

  return (
    <Modal open={open} title="Tovar qidirish (F2)" width={760} footer={null} onCancel={onClose} afterOpenChange={focusFirstField} destroyOnHidden>
      {picked ? (
        <>
          <Typography.Paragraph strong>{picked.name} — qadoqni tanlang:</Typography.Paragraph>
          <Space wrap>
            {picked.packages
              .filter((x) => x.is_active)
              .map((pkg) => (
                <Button key={pkg.id} size="large" onClick={() => addPackage(picked, pkg)}>
                  {pkg.name} {num(pkg.ratio) !== 1 && `(${fmtQty(pkg.ratio)})`}
                </Button>
              ))}
            <Button type="link" onClick={() => setPicked(null)}>
              Orqaga
            </Button>
          </Space>
        </>
      ) : (
        <>
          <Input.Search
            autoFocus
            size="large"
            placeholder="Nomi, artikul yoki PLU"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            onPressEnter={() => rows[0] && pickProduct(rows[0])}
            style={{ marginBottom: 12 }}
          />
          <Table
            size="small"
            rowKey="id"
            loading={loading}
            dataSource={rows}
            pagination={false}
            scroll={{ y: 420 }}
            onRow={(r) => ({ onClick: () => pickProduct(r), style: { cursor: 'pointer' } })}
            columns={[
              {
                title: 'Tovar',
                dataIndex: 'name',
                render: (v, r) => (
                  <>
                    {v} {r.is_weighted && <Tag color="purple">PLU {r.plu_code}</Tag>}
                  </>
                ),
              },
              { title: 'Shtrix-kod', dataIndex: 'barcode', width: 150 },
              { title: 'Qoldiq', width: 110, align: 'right', render: (_, r) => `${fmtQty(r.stock_quantity)} ${r.unit_name}` },
              { title: 'Narx', dataIndex: 'retail_price', width: 130, align: 'right', render: (v) => <Money value={v} /> },
            ]}
          />
        </>
      )}
    </Modal>
  )
}

/* ---------------- Markirovka ---------------- */

export function MarkingDialog({
  line,
  onClose,
  onSave,
}: {
  line: CartLine | null
  onClose: () => void
  onSave: (codes: string[]) => void
}) {
  const [codes, setCodes] = useState<string[]>([])
  const [value, setValue] = useState('')
  const inputRef = useRef<InputRef>(null)
  useEffect(() => {
    setCodes(line?.marking_codes ?? [])
    setValue('')
  }, [line])
  if (!line) return null
  const need = Math.round(line.quantity)
  const add = () => {
    const c = value.trim()
    setValue('')
    if (!c) return
    if (codes.includes(c)) return fb.message.warning('Bu kod allaqachon skanerlangan')
    if (codes.length >= need) return fb.message.warning(`Faqat ${need} ta kod kerak`)
    const next = [...codes, c]
    setCodes(next)
    // Hammasi skanerlangach — avtomatik saqlash (kassir qo'shimcha bosmasin)
    if (next.length === need) onSave(next)
  }
  return (
    <Modal
      open
      title={`Markirovka: ${line.product_name}`}
      onCancel={onClose}
      okText="Saqlash"
      cancelText="Bekor"
      okButtonProps={{ disabled: codes.length !== need }}
      onOk={() => onSave(codes)}
      afterOpenChange={(o) => o && inputRef.current?.focus()}
      destroyOnHidden
    >
      <Alert
        type="info"
        showIcon
        style={{ marginBottom: 12 }}
        message={`Har bir dona/qadoqdagi DataMatrix kodni skanerlang: ${codes.length} / ${need}`}
      />
      <Input ref={inputRef} autoFocus size="large" placeholder="Kodni skanerlang" value={value} onChange={(e) => setValue(e.target.value)} onPressEnter={add} />
      <List
        size="small"
        style={{ marginTop: 12, maxHeight: 260, overflow: 'auto' }}
        dataSource={codes}
        renderItem={(c) => (
          <List.Item actions={[<a key="d" onClick={() => setCodes(codes.filter((x) => x !== c))}>o'chirish</a>]}>
            <Typography.Text code ellipsis style={{ maxWidth: 380 }}>
              {c}
            </Typography.Text>
          </List.Item>
        )}
      />
    </Modal>
  )
}

/* ---------------- Menejer tasdig'i ---------------- */

export function ApproverDialog({ open, onClose, onApprove }: { open: boolean; onClose: () => void; onApprove: (a: Approver) => void }) {
  return (
    <FormModal<Approver>
      open={open}
      title="Menejer tasdig'i"
      okText="Tasdiqlash"
      width={400}
      onClose={onClose}
      onSubmit={async (v) => onApprove(v)}
    >
      <Alert type="warning" showIcon style={{ marginBottom: 12 }} message="Chegirma sizning limitingizdan oshdi. Menejer login va PIN kodini kiritsin." />
      <Form.Item name="username" label="Menejer logini" rules={[{ required: true }]}>
        <Input autoFocus autoComplete="off" />
      </Form.Item>
      <Form.Item name="pin" label="PIN" rules={[{ required: true }]}>
        <Input.Password autoComplete="new-password" />
      </Form.Item>
    </FormModal>
  )
}

/* ---------------- Mijoz tanlash (F4) ---------------- */

export function CustomerDialog({
  open,
  onClose,
  onPick,
}: {
  open: boolean
  onClose: () => void
  onPick: (c: PosCustomer | null) => void
}) {
  const { can } = useAuth()
  const [creating, setCreating] = useState(false)
  return (
    <>
      <Modal open={open && !creating} title="Mijoz (F4)" footer={null} onCancel={onClose} afterOpenChange={focusFirstField} destroyOnHidden width={520}>
        <RemoteSelect<Customer>
          url="customers/"
          params={{ is_active: true }}
          autoFocus
          open
          size="large"
          style={{ width: '100%' }}
          placeholder="Ism yoki telefon"
          getLabel={(c) => (
            <Space style={{ justifyContent: 'space-between', width: '100%' }}>
              <span>
                {c.full_name} · {c.phone}
              </span>
              {num(c.debt_balance) > 0 && <Typography.Text type="danger">qarz {fmtMoney(c.debt_balance)}</Typography.Text>}
            </Space>
          )}
          onChange={(_, row) => {
            if (row) onPick(row)
          }}
        />
        <Space style={{ marginTop: 240 }}>
          <Button onClick={() => onPick(null)}>Mijozsiz</Button>
          {can('customer.manage') && <Button onClick={() => setCreating(true)}>Yangi mijoz</Button>}
        </Space>
      </Modal>
      <FormModal<{ full_name: string; phone: string }>
        open={creating}
        title="Yangi mijoz"
        onClose={() => setCreating(false)}
        onSubmit={async (v) => {
          const { data } = await api.post<Customer>('customers/', v)
          onPick(data)
        }}
      >
        <Form.Item name="full_name" label="F.I.Sh." rules={[{ required: true }]}>
          <Input autoFocus />
        </Form.Item>
        <Form.Item name="phone" label="Telefon" rules={[{ required: true }]}>
          <Input placeholder="+998..." />
        </Form.Item>
      </FormModal>
    </>
  )
}

/* ---------------- Qaytarish ---------------- */

export function ReturnDialog({ open, shiftId, onClose }: { open: boolean; shiftId: number; onClose: () => void }) {
  const [number, setNumber] = useState('')
  const [sale, setSale] = useState<Sale | null>(null)
  const [qty, setQty] = useState<Record<number, number>>({})
  const [codes, setCodes] = useState<Record<number, string>>({})
  const [method, setMethod] = useState<number | undefined>()
  const [reason, setReason] = useState('')
  const [saving, setSaving] = useState(false)
  const [done, setDone] = useState<SaleReturn | null>(null)

  useEffect(() => {
    if (!open) {
      setNumber('')
      setSale(null)
      setQty({})
      setCodes({})
      setReason('')
      setDone(null)
    }
  }, [open])

  const find = async () => {
    const n = number.trim().toUpperCase()
    if (!n) return
    try {
      const { data } = await api.get<Sale>('sales/find/', { params: { number: n.startsWith('S-') ? n : `S-${n.padStart(6, '0')}` } })
      setSale(data)
      setQty({})
    } catch (e) {
      showError(e)
    }
  }

  const items = (sale?.items ?? []).map((it) => ({ ...it, left: num(it.quantity) - num(it.returned_quantity) }))
  const chosen = items.filter((it) => (qty[it.id] ?? 0) > 0)
  const estimate = chosen.reduce((s, it) => s + (num(it.net_total) * (qty[it.id] ?? 0)) / num(it.quantity), 0)

  const submit = async () => {
    if (!sale || !chosen.length) return
    if (!reason.trim()) return fb.message.warning('Sababni kiriting')
    setSaving(true)
    try {
      const { data } = await api.post<SaleReturn>(`sales/${sale.id}/return/`, {
        shift_id: shiftId,
        reason,
        refund_method_id: method ?? null,
        items: chosen.map((it) => ({
          sale_item_id: it.id,
          quantity: String(qty[it.id]),
          marking_codes: (codes[it.id] ?? '')
            .split(/\s+/)
            .map((x) => x.trim())
            .filter(Boolean),
        })),
      })
      setDone(data)
    } catch (e) {
      showError(e)
    } finally {
      setSaving(false)
    }
  }

  return (
    <Modal
      open={open}
      title="Qaytarish (chek bo'yicha)"
      width={820}
      onCancel={onClose}
      afterOpenChange={focusFirstField}
      destroyOnHidden
      maskClosable={false}
      footer={
        done ? (
          <Button type="primary" onClick={onClose}>
            Yopish
          </Button>
        ) : (
          <Space>
            <Button onClick={onClose}>Bekor</Button>
            <Button type="primary" danger loading={saving} disabled={!chosen.length} onClick={submit}>
              Qaytarishni rasmiylashtirish
            </Button>
          </Space>
        )
      }
    >
      {done ? (
        <Alert
          type="success"
          showIcon
          message={`Qaytarish ${done.number} rasmiylashtirildi`}
          description={
            <>
              Jami: <b>{fmtMoney(done.total_amount)}</b>
              {num(done.debt_reduction_amount) > 0 && <> · Qarzdan ayrildi: <b>{fmtMoney(done.debt_reduction_amount)}</b></>}
              {num(done.refund_amount) > 0 && (
                <>
                  {' '}
                  · Mijozga qaytariladi: <b>{fmtMoney(done.refund_amount)}</b> ({done.refund_method_name})
                </>
              )}
            </>
          }
        />
      ) : (
        <>
          <Space.Compact style={{ width: '100%', marginBottom: 12 }}>
            <Input
              autoFocus
              size="large"
              placeholder="Chek raqami (masalan S-000012 yoki 12)"
              value={number}
              onChange={(e) => setNumber(e.target.value)}
              onPressEnter={find}
            />
            <Button size="large" type="primary" onClick={find}>
              Topish
            </Button>
          </Space.Compact>
          {sale && (
            <>
              {sale.status === 'cancelled' && <Alert type="error" showIcon message="Bu chek bekor qilingan" style={{ marginBottom: 12 }} />}
              {sale.status === 'returned' && <Alert type="warning" showIcon message="Bu chek to'liq qaytarilgan" style={{ marginBottom: 12 }} />}
              <Typography.Paragraph>
                <b>{sale.number}</b> · {sale.cashier_name} · <Money value={sale.total_amount} />
                {sale.customer_name && <> · {sale.customer_name}</>}
                {num(sale.debt_remaining) > 0 && (
                  <Typography.Text type="danger"> · qolgan nasiya {fmtMoney(sale.debt_remaining)}</Typography.Text>
                )}
              </Typography.Paragraph>
              <Table
                size="small"
                rowKey="id"
                pagination={false}
                dataSource={items}
                columns={[
                  { title: 'Tovar', render: (_, r) => `${r.product_name} (${r.package_name})` },
                  { title: 'Sotilgan', align: 'right', render: (_, r) => fmtQty(r.quantity) },
                  { title: 'Qolgan', align: 'right', render: (_, r) => fmtQty(r.left) },
                  { title: 'Summa', align: 'right', render: (_, r) => <Money value={r.net_total} /> },
                  {
                    title: 'Qaytariladi',
                    width: 130,
                    render: (_, r) => (
                      <InputNumber
                        min={0}
                        max={r.left}
                        value={qty[r.id] ?? 0}
                        disabled={r.left <= 0}
                        onChange={(v) => setQty((q) => ({ ...q, [r.id]: Number(v) || 0 }))}
                        style={{ width: '100%' }}
                      />
                    ),
                  },
                ]}
                expandable={{
                  rowExpandable: (r) => r.markings.length > 0,
                  expandedRowRender: (r) => (
                    <Input.TextArea
                      rows={2}
                      placeholder="Qaytariladigan markirovka kodlari (har birini skanerlang)"
                      value={codes[r.id] ?? ''}
                      onChange={(e) => setCodes((c) => ({ ...c, [r.id]: e.target.value }))}
                    />
                  ),
                }}
              />
              <Space wrap style={{ marginTop: 12, width: '100%' }} align="start">
                <div>
                  <div>Pul qaytarish usuli</div>
                  <PaymentMethodSelect style={{ width: 200 }} value={method} onChange={setMethod} allowClear />
                </div>
                <div style={{ flex: 1, minWidth: 260 }}>
                  <div>Sabab</div>
                  <Input value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Masalan: sifatsiz" />
                </div>
                <div>
                  <div>Taxminiy summa</div>
                  <Typography.Text strong style={{ fontSize: 18 }}>
                    {fmtMoney(estimate)}
                  </Typography.Text>
                </div>
              </Space>
              <Typography.Paragraph type="secondary" style={{ marginTop: 8, marginBottom: 0 }}>
                Chek nasiya bo'lsa, summa avval qolgan qarzdan ayriladi, qolgani pul bilan qaytariladi.
              </Typography.Paragraph>
            </>
          )}
        </>
      )}
    </Modal>
  )
}

/* ---------------- Kassa kirim/chiqim ---------------- */

export function CashOpDialog({ open, shiftId, onClose }: { open: boolean; shiftId: number; onClose: () => void }) {
  return (
    <FormModal<{ type: 'in' | 'out'; amount: string; reason: string }>
      open={open}
      title="Kassa kirim / chiqim"
      initialValues={{ type: 'out' }}
      onClose={onClose}
      onSubmit={async (v) => {
        await api.post('cash-operations/', { ...v, shift: shiftId })
        fb.message.success('Saqlandi')
      }}
    >
      <Form.Item name="type">
        <Radio.Group
          optionType="button"
          buttonStyle="solid"
          options={[
            { value: 'in', label: 'Kassaga pul qo\'yish' },
            { value: 'out', label: 'Kassadan pul olish' },
          ]}
        />
      </Form.Item>
      <Form.Item name="amount" label="Summa" rules={[{ required: true }]}>
        <MoneyInput autoFocus />
      </Form.Item>
      <Form.Item name="reason" label="Sabab" rules={[{ required: true }]}>
        <AutoComplete
          options={['Inkassatsiya', 'Maydalash', "Xo'jalik xarajati"].map((v) => ({ value: v }))}
          placeholder="Tanlang yoki yozing"
        />
      </Form.Item>
    </FormModal>
  )
}

/* ---------------- Mijozdan qarz to'lovi ---------------- */

export function DebtPaymentDialog({ open, shiftId, onClose }: { open: boolean; shiftId: number; onClose: () => void }) {
  const [customer, setCustomer] = useState<Customer | null>(null)
  useEffect(() => {
    if (!open) setCustomer(null)
  }, [open])
  return (
    <FormModal<{ customer: number; payment_method: number; amount: string; note?: string }>
      open={open}
      title="Mijozdan qarz to'lovi"
      okText="Qabul qilish"
      onClose={onClose}
      onSubmit={async (v) => {
        await api.post(`customers/${v.customer}/pay/`, { payment_method: v.payment_method, amount: v.amount, note: v.note, shift: shiftId })
        fb.message.success("To'lov qabul qilindi")
      }}
    >
      <Form.Item name="customer" label="Mijoz" rules={[{ required: true }]}>
        <RemoteSelect<Customer>
          url="customers/"
          params={{ has_debt: true }}
          style={{ width: '100%' }}
          placeholder="Qarzdor mijozni qidiring"
          getLabel={(c) => `${c.full_name} · ${c.phone} · ${fmtMoney(c.debt_balance)}`}
          onChange={(_, row) => setCustomer(row ?? null)}
        />
      </Form.Item>
      {customer && (
        <Typography.Paragraph>
          Joriy qarz: <Money value={customer.debt_balance} strong colored />
          {num(customer.overdue_amount) > 0 && <Tag color="red" style={{ marginLeft: 8 }}>muddati o'tgan {fmtMoney(customer.overdue_amount)}</Tag>}
        </Typography.Paragraph>
      )}
      <Form.Item name="payment_method" label="To'lov usuli" rules={[{ required: true }]}>
        <PaymentMethodSelect />
      </Form.Item>
      <Form.Item name="amount" label="Summa" rules={[{ required: true }]}>
        <MoneyInput />
      </Form.Item>
      <Form.Item name="note" label="Izoh">
        <Input />
      </Form.Item>
    </FormModal>
  )
}
