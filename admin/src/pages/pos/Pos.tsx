import {
  AppstoreOutlined,
  BarcodeOutlined,
  DeleteOutlined,
  DollarOutlined,
  FileTextOutlined,
  HistoryOutlined,
  LockOutlined,
  LogoutOutlined,
  PrinterOutlined,
  RollbackOutlined,
  SearchOutlined,
  SwapOutlined,
  UserOutlined,
  WalletOutlined,
} from '@ant-design/icons'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import {
  Alert,
  Button,
  Card,
  Drawer,
  Empty,
  Input,
  InputNumber,
  Modal,
  Result,
  Space,
  Spin,
  Table,
  Tag,
  Tooltip,
  Typography,
  type InputRef,
} from 'antd'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { api, shopKey, toArray } from '../../api/client'
import type { CashRegister, Sale, SaleListItem, Shift, ShiftReport } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { Money } from '../../components/display'
import { FormModal } from '../../components/FormModal'
import { MoneyInput } from '../../components/inputs'
import { useRefList } from '../../hooks/useTable'
import { fb, showError } from '../../lib/feedback'
import { fmtDateTime, fmtMoney, fmtQty, num } from '../../lib/format'
import { CloseShiftForm, ShiftReportView } from '../cash/Shifts'
import {
  ApproverDialog,
  CashOpDialog,
  CustomerDialog,
  DebtPaymentDialog,
  MarkingDialog,
  ProductSearchDialog,
  ReturnDialog,
} from './Dialogs'
import { PaymentDialog } from './PaymentDialog'
import { Receipt, useStore } from './Receipt'
import type { CartLine, ScanResult } from './types'
import { useCart } from './useCart'
import './pos.css'

const REGISTER_KEY = 'pos_register_id'

/* =============================== Kirish nuqtasi =============================== */

export default function Pos() {
  const { user } = useAuth()
  const { data: registers, isLoading } = useRefList<CashRegister>('cash-registers/')
  const active = (registers ?? []).filter((r) => r.is_active)
  const [registerId, setRegisterId] = useState<number | null>(() => Number(localStorage.getItem(shopKey(REGISTER_KEY))) || null)

  useEffect(() => {
    if (!registers) return
    if (registerId && active.some((r) => r.id === registerId)) return
    if (active.length === 1) choose(active[0].id)
    else setRegisterId(null)
  }, [registers]) // eslint-disable-line react-hooks/exhaustive-deps

  const choose = (id: number | null) => {
    if (id) localStorage.setItem(shopKey(REGISTER_KEY), String(id))
    else localStorage.removeItem(shopKey(REGISTER_KEY))
    setRegisterId(id)
  }

  const shiftQ = useQuery({
    queryKey: ['pos-shift', registerId],
    queryFn: () => api.get<Shift | null>('shifts/current/', { params: { cash_register: registerId } }).then((r) => r.data),
    enabled: !!registerId,
  })

  const register = active.find((r) => r.id === registerId)
  if (isLoading || (registerId && shiftQ.isLoading)) return <FullSpin />
  if (!register)
    return (
      <Center>
        <Card title="Kassani tanlang" style={{ width: 420 }}>
          {active.length ? (
            <Space direction="vertical" style={{ width: '100%' }}>
              {active.map((r) => (
                <Button key={r.id} block size="large" onClick={() => choose(r.id)}>
                  {r.name}
                </Button>
              ))}
            </Space>
          ) : (
            <Empty description="Faol kassa yo'q. Admin panelda kassa qo'shing." />
          )}
        </Card>
      </Center>
    )

  const shift = shiftQ.data
  if (!shift) return <OpenShiftScreen register={register} onChangeRegister={() => choose(null)} onOpened={() => shiftQ.refetch()} />
  if (shift.active_cashier?.id !== user?.id)
    return <TakeOverScreen shift={shift} onDone={() => shiftQ.refetch()} onChangeRegister={() => choose(null)} />
  return <Terminal register={register} shift={shift} onShiftClosed={() => shiftQ.refetch()} onChangeRegister={() => choose(null)} />
}

function Center({ children }: { children: React.ReactNode }) {
  return <div className="pos-center">{children}</div>
}
function FullSpin() {
  return (
    <Center>
      <Spin size="large" />
    </Center>
  )
}

function OpenShiftScreen({ register, onOpened, onChangeRegister }: { register: CashRegister; onOpened: () => void; onChangeRegister: () => void }) {
  const { can } = useAuth()
  const [cash, setCash] = useState<string>('0')
  const [saving, setSaving] = useState(false)
  const open = async () => {
    setSaving(true)
    try {
      await api.post('shifts/open/', { cash_register: register.id, opening_cash: cash || '0' })
      fb.message.success('Smena ochildi')
      onOpened()
    } catch (e) {
      showError(e)
    } finally {
      setSaving(false)
    }
  }
  return (
    <Center>
      <Card title={`${register.name} — smena yopiq`} style={{ width: 440 }}>
        {can('shift.open') ? (
          <>
            <Typography.Paragraph>Kassadagi boshlang'ich naqd pulni kiriting:</Typography.Paragraph>
            <MoneyInput size="large" value={cash} onChange={(v) => setCash(v ?? '0')} autoFocus onPressEnter={open} />
            <Button type="primary" size="large" block style={{ marginTop: 16 }} loading={saving} onClick={open}>
              Smenani ochish
            </Button>
          </>
        ) : (
          <Alert type="warning" showIcon message="Smena ochishga ruxsatingiz yo'q." />
        )}
        <Space style={{ marginTop: 16 }}>
          <Button type="link" onClick={onChangeRegister}>
            Boshqa kassa
          </Button>
          <AdminOrLogout />
        </Space>
      </Card>
    </Center>
  )
}

function TakeOverScreen({ shift, onDone, onChangeRegister }: { shift: Shift; onDone: () => void; onChangeRegister: () => void }) {
  const { user } = useAuth()
  const [cash, setCash] = useState<string>('')
  const [saving, setSaving] = useState(false)
  const take = async () => {
    setSaving(true)
    try {
      await api.post(`shifts/${shift.id}/change_cashier/`, { cashier: user!.id, handover_cash: cash || null })
      fb.message.success('Smena sizga o\'tdi')
      onDone()
    } catch (e) {
      showError(e)
    } finally {
      setSaving(false)
    }
  }
  return (
    <Center>
      <Card title={`${shift.cash_register_name} — smena #${shift.id}`} style={{ width: 460 }}>
        <Alert
          type="info"
          showIcon
          style={{ marginBottom: 16 }}
          message={shift.active_cashier ? `Hozir smenada: ${shift.active_cashier.name}` : 'Smenada faol kassir yo\'q'}
          description="Kassada bir vaqtda bitta kassir ishlaydi. Smenani qabul qilsangiz, oldingi kassirning ishi tugaydi."
        />
        <Typography.Paragraph>Topshirilgan naqd (ixtiyoriy, sanab kiriting):</Typography.Paragraph>
        <MoneyInput size="large" value={cash} onChange={(v) => setCash(v ?? '')} />
        <Button type="primary" size="large" block style={{ marginTop: 16 }} loading={saving} onClick={take} icon={<SwapOutlined />}>
          Smenani qabul qilish
        </Button>
        <Space style={{ marginTop: 16 }}>
          <Button type="link" onClick={onChangeRegister}>
            Boshqa kassa
          </Button>
          <AdminOrLogout />
        </Space>
      </Card>
    </Center>
  )
}

/* =============================== Kassa terminali =============================== */

type Dialog = null | 'search' | 'customer' | 'pay' | 'approve' | 'return' | 'cashop' | 'debt' | 'close' | 'x' | 'history'

function Terminal({
  register,
  shift,
  onShiftClosed,
  onChangeRegister,
}: {
  register: CashRegister
  shift: Shift
  onShiftClosed: () => void
  onChangeRegister: () => void
}) {
  const { user, can, logout, cashierOnly } = useAuth()
  const navigate = useNavigate()
  const qc = useQueryClient()
  const { data: store } = useStore()
  const cart = useCart(shopKey(`pos_cart_${shift.id}`), shift.id)
  const [dialog, setDialog] = useState<Dialog>(null)
  const [markingLine, setMarkingLine] = useState<CartLine | null>(null)
  const [receipt, setReceipt] = useState<Sale | null>(null)
  const [code, setCode] = useState('')
  const [scanning, setScanning] = useState(false)
  const [selectedKey, setSelectedKey] = useState<string | null>(null)
  const scanRef = useRef<InputRef>(null)

  const busy = dialog !== null || markingLine !== null || receipt !== null
  const focusScan = useCallback(() => setTimeout(() => scanRef.current?.focus(), 50), [])
  const closeDialog = useCallback(() => {
    setDialog(null)
    focusScan()
  }, [focusScan])

  useEffect(() => {
    if (!busy) focusScan()
  }, [busy, focusScan])

  const [pendingMarking, setPendingMarking] = useState<number | null>(null)
  const addLine = useCallback(
    (s: ScanResult, weighted: boolean) => {
      cart.addScan(s, weighted)
      if (s.requires_marking) setPendingMarking(s.package_id)
    },
    [cart],
  )

  const scan = async (raw: string) => {
    const c = raw.trim()
    setCode('')
    if (!c) return
    setScanning(true)
    try {
      const { data } = await api.get<ScanResult>('products/scan/', { params: { code: c, customer: cart.customer?.id } })
      if (num(data.stock_quantity) <= 0) fb.message.warning(`${data.product_name}: omborda qoldiq yo'q`)
      addLine(data, !!data.scale || !!data.is_weighted)
    } catch (e) {
      showError(e)
    } finally {
      setScanning(false)
    }
  }

  // Markirovkali tovar qo'shilgach — kodlarni skanerlash oynasi
  useEffect(() => {
    if (pendingMarking === null) return
    const line = cart.lines.find((l) => l.package_id === pendingMarking)
    setPendingMarking(null)
    if (line && line.marking_codes.length < Math.round(line.quantity)) setMarkingLine(line)
  }, [pendingMarking, cart.lines])

  const startPay = useCallback(() => {
    if (!cart.lines.length) return
    if (cart.missingMarkings.length) {
      setMarkingLine(cart.missingMarkings[0])
      return
    }
    if (cart.needsApproval) {
      setDialog('approve')
      return
    }
    if (!cart.quote || cart.quoting) {
      if (cart.quoteError) showError(new Error(cart.quoteError))
      return
    }
    setDialog('pay')
  }, [cart])

  const clearCart = () => {
    if (!cart.lines.length) return
    Modal.confirm({
      title: 'Chekni tozalaysizmi?',
      okText: 'Tozalash',
      okButtonProps: { danger: true },
      cancelText: "Yo'q",
      onOk: () => {
        cart.clear()
        focusScan()
      },
    })
  }

  // Klaviatura
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'F2') {
        e.preventDefault()
        if (!busy) setDialog('search')
      } else if (e.key === 'F4') {
        e.preventDefault()
        if (!busy) setDialog('customer')
      } else if (e.key === 'F8') {
        e.preventDefault()
        if (!busy && can('sale.return')) setDialog('return')
      } else if (e.key === 'F9') {
        e.preventDefault()
        if (!busy) startPay()
      } else if (e.key === 'Delete' && !busy && selectedKey && document.activeElement === scanRef.current?.input) {
        cart.remove(selectedKey)
        setSelectedKey(null)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [busy, startPay, can, selectedKey, cart])

  const quoteLines = cart.quote?.lines ?? []
  const rows = cart.lines.map((l, i) => ({ line: l, q: quoteLines.length === cart.lines.length ? quoteLines[i] : undefined, idx: i + 1 }))
  const itemsCount = cart.lines.reduce((s, l) => s + (l.weighted ? 1 : l.quantity), 0)

  const onSaleDone = (sale: Sale) => {
    setDialog(null)
    cart.clear()
    setReceipt(sale)
    qc.invalidateQueries({ queryKey: ['pos-history'] })
  }

  return (
    <div className="pos">
      {/* ---------- Yuqori panel ---------- */}
      <header className="pos-head">
        <Space size={16}>
          <span className="pos-brand">
            <AppstoreOutlined /> {store?.name || 'POS'}
          </span>
          <Tag color="blue" className="pos-tag" onClick={onChangeRegister} style={{ cursor: 'pointer' }}>
            {register.name}
          </Tag>
          <span className="pos-muted">
            Smena #{shift.id} · {fmtDateTime(shift.opened_at)}
          </span>
        </Space>
        <Space wrap>
          <Button icon={<HistoryOutlined />} onClick={() => setDialog('history')}>
            Cheklar
          </Button>
          {can('sale.return') && (
            <Button icon={<RollbackOutlined />} onClick={() => setDialog('return')}>
              Qaytarish <kbd>F8</kbd>
            </Button>
          )}
          {can('customer.payment') && (
            <Button icon={<WalletOutlined />} onClick={() => setDialog('debt')}>
              Qarz to'lovi
            </Button>
          )}
          {can('cash.operation') && (
            <Button icon={<DollarOutlined />} onClick={() => setDialog('cashop')}>
              Kirim/chiqim
            </Button>
          )}
          <Button icon={<FileTextOutlined />} onClick={() => setDialog('x')}>
            X-hisobot
          </Button>
          {can('shift.close') && (
            <Button icon={<LockOutlined />} danger onClick={() => setDialog('close')}>
              Smenani yopish
            </Button>
          )}
          {!cashierOnly && (
            <Tooltip title="Admin panel">
              <Button icon={<AppstoreOutlined />} onClick={() => navigate('/')} />
            </Tooltip>
          )}
          <span className="pos-user">
            <UserOutlined /> {user?.full_name || user?.username}
          </span>
          <Tooltip title="Chiqish">
            <Button icon={<LogoutOutlined />} onClick={logout} />
          </Tooltip>
        </Space>
      </header>

      <main className="pos-body">
        {/* ---------- Savat ---------- */}
        <section className="pos-left">
          <div className="pos-scan">
            <Input
              ref={scanRef}
              size="large"
              prefix={<BarcodeOutlined />}
              placeholder="Shtrix-kodni skanerlang yoki kiriting, Enter"
              value={code}
              onChange={(e) => setCode(e.target.value)}
              onPressEnter={() => scan(code)}
              readOnly={scanning || busy}
              allowClear
            />
            <Button size="large" icon={<SearchOutlined />} onClick={() => setDialog('search')}>
              Qidirish <kbd>F2</kbd>
            </Button>
          </div>
          <div className="pos-table">
            <Table
              size="middle"
              rowKey={(r) => r.line.key}
              dataSource={rows}
              pagination={false}
              sticky
              locale={{ emptyText: <Empty image={Empty.PRESENTED_IMAGE_SIMPLE} description="Chek bo'sh — tovarni skanerlang" /> }}
              rowClassName={(r) => (r.line.key === selectedKey ? 'pos-row-selected' : '')}
              onRow={(r) => ({ onClick: () => setSelectedKey(r.line.key) })}
              columns={[
                { title: '#', width: 44, render: (_, r) => r.idx },
                {
                  title: 'Tovar',
                  render: (_, { line, q }) => (
                    <div>
                      <div className="pos-pname">{line.product_name}</div>
                      <Space size={4} wrap>
                        <Tag>{line.package_name}</Tag>
                        {q?.promotion && <Tag color="green">{q.promotion}</Tag>}
                        {line.requires_marking && (
                          <Tag
                            color={line.marking_codes.length === Math.round(line.quantity) ? 'blue' : 'red'}
                            style={{ cursor: 'pointer' }}
                            onClick={(e) => {
                              e.stopPropagation()
                              setMarkingLine(line)
                            }}
                          >
                            Markirovka {line.marking_codes.length}/{Math.round(line.quantity)}
                          </Tag>
                        )}
                        {line.quantity * line.ratio > line.stock && <Tag color="orange">qoldiq {fmtQty(line.stock)}</Tag>}
                      </Space>
                    </div>
                  ),
                },
                {
                  title: 'Narx',
                  width: 130,
                  align: 'right',
                  render: (_, { line, q }) => <Money value={q ? q.unit_price : line.unit_price} />,
                },
                {
                  title: 'Miqdor',
                  width: 150,
                  render: (_, { line }) => (
                    <InputNumber
                      min={line.weighted ? 0.001 : 1}
                      step={line.weighted ? 0.1 : 1}
                      precision={line.weighted ? 3 : 0}
                      value={line.quantity}
                      onChange={(v) => v && cart.update(line.key, { quantity: Number(v) })}
                      onPressEnter={focusScan}
                      style={{ width: '100%' }}
                    />
                  ),
                },
                ...(can('sale.discount') || can('sale.discount_unlimited')
                  ? [
                      {
                        title: 'Chegirma',
                        width: 140,
                        render: (_: unknown, { line, q }: (typeof rows)[number]) => (
                          <Tooltip title={q && num(q.promo_discount) > 0 ? `Aksiya: ${fmtMoney(q.promo_discount)}` : undefined}>
                            <InputNumber
                              min={0}
                              step={1000}
                              value={line.discount_amount || null}
                              placeholder="0"
                              formatter={(v) => (v ? String(v).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') : '')}
                              parser={(v) => Number((v ?? '').replace(/\s/g, '')) || 0}
                              onChange={(v) => cart.update(line.key, { discount_amount: Number(v) || 0 })}
                              style={{ width: '100%' }}
                            />
                          </Tooltip>
                        ),
                      },
                    ]
                  : []),
                {
                  title: 'Summa',
                  width: 140,
                  align: 'right',
                  render: (_, { line, q }) =>
                    q ? <Money value={q.total} strong /> : <Typography.Text type="secondary">{fmtMoney(line.quantity * line.unit_price)}</Typography.Text>,
                },
                {
                  width: 48,
                  render: (_, { line }) => (
                    <Button
                      type="text"
                      danger
                      icon={<DeleteOutlined />}
                      onClick={(e) => {
                        e.stopPropagation()
                        cart.remove(line.key)
                        focusScan()
                      }}
                    />
                  ),
                },
              ]}
            />
          </div>
        </section>

        {/* ---------- O'ng panel ---------- */}
        <aside className="pos-right">
          <Card size="small" className="pos-customer">
            {cart.customer ? (
              <Space direction="vertical" size={2} style={{ width: '100%' }}>
                <Space style={{ justifyContent: 'space-between', width: '100%' }}>
                  <Typography.Text strong>
                    <UserOutlined /> {cart.customer.full_name}
                  </Typography.Text>
                  <Space size={4}>
                    <Button size="small" onClick={() => setDialog('customer')}>
                      O'zgartirish
                    </Button>
                    <Button size="small" danger onClick={() => cart.setCustomer(null)}>
                      ×
                    </Button>
                  </Space>
                </Space>
                <Typography.Text type="secondary">{cart.customer.phone}</Typography.Text>
                <Space size={4} wrap>
                  {cart.customer.price_type_name && <Tag color="purple">{cart.customer.price_type_name} narx</Tag>}
                  {num(cart.customer.debt_balance) !== 0 && (
                    <Tag color={num(cart.customer.debt_balance) > 0 ? 'red' : 'green'}>
                      {num(cart.customer.debt_balance) > 0 ? 'Qarz' : 'Avans'} {fmtMoney(Math.abs(num(cart.customer.debt_balance)))}
                    </Tag>
                  )}
                  {cart.customer.debt_limit !== null && <Tag>Limit {fmtMoney(cart.customer.debt_limit)}</Tag>}
                </Space>
              </Space>
            ) : (
              <Button block icon={<UserOutlined />} onClick={() => setDialog('customer')}>
                Mijoz tanlash <kbd>F4</kbd>
              </Button>
            )}
          </Card>

          <div className="pos-totals">
            <Row label="Pozitsiyalar">{cart.lines.length} ta · {fmtQty(itemsCount)}</Row>
            <Row label="Oraliq summa">{fmtMoney(cart.quote?.subtotal ?? 0)}</Row>
            <Row label="Aksiya va chegirmalar">
              <Typography.Text type={num(cart.quote?.items_discount) > 0 ? 'success' : undefined}>
                −{fmtMoney(cart.quote?.items_discount ?? 0)}
              </Typography.Text>
            </Row>
            {cart.quote?.receipt_promotion && (
              <Row label={`Aksiya: ${cart.quote.receipt_promotion}`}>
                <Typography.Text type="success">
                  −{fmtMoney(num(cart.quote.receipt_discount) - num(cart.receiptDiscount))}
                </Typography.Text>
              </Row>
            )}
            {(can('sale.discount') || can('sale.discount_unlimited')) && (
              <Row label="Chek chegirmasi">
                <InputNumber
                  size="small"
                  min={0}
                  step={1000}
                  value={cart.receiptDiscount || null}
                  placeholder="0"
                  formatter={(v) => (v ? String(v).replace(/\B(?=(\d{3})+(?!\d))/g, ' ') : '')}
                  parser={(v) => Number((v ?? '').replace(/\s/g, '')) || 0}
                  onChange={(v) => cart.setReceiptDiscount(Number(v) || 0)}
                  style={{ width: 140 }}
                />
              </Row>
            )}
            {num(cart.quote?.vat_amount) > 0 && <Row label="shu jumladan QQS">{fmtMoney(cart.quote?.vat_amount)}</Row>}
            <div className="pos-total">
              <span>JAMI</span>
              <span>{cart.quoting && !cart.quote ? <Spin size="small" /> : fmtMoney(cart.quote?.total ?? 0)}</span>
            </div>
            {cart.approver && (
              <Alert
                type="success"
                showIcon
                style={{ marginBottom: 8 }}
                message={`Chegirma tasdiqlandi: ${cart.approver.username}`}
                action={
                  <Button size="small" type="text" onClick={() => cart.setApprover(null)}>
                    ×
                  </Button>
                }
              />
            )}
            {cart.quoteError && (
              <Alert
                type={cart.needsApproval ? 'warning' : 'error'}
                showIcon
                style={{ marginBottom: 8, whiteSpace: 'pre-line' }}
                message={cart.quoteError}
                action={
                  cart.needsApproval && (
                    <Button size="small" onClick={() => setDialog('approve')}>
                      Tasdiqlash
                    </Button>
                  )
                }
              />
            )}
          </div>

          <Space direction="vertical" style={{ width: '100%' }}>
            <Button
              type="primary"
              size="large"
              block
              className="pos-pay"
              disabled={!cart.lines.length || (!!cart.quoteError && !cart.needsApproval)}
              onClick={startPay}
            >
              To'lash <kbd>F9</kbd>
            </Button>
            <Button block danger disabled={!cart.lines.length} onClick={clearCart}>
              Chekni tozalash
            </Button>
          </Space>
          <div className="pos-hints">
            <kbd>F2</kbd> qidirish · <kbd>F4</kbd> mijoz · <kbd>F8</kbd> qaytarish · <kbd>F9</kbd> to'lov · <kbd>Del</kbd> tanlangan qatorni o'chirish
          </div>
        </aside>
      </main>

      {/* ---------- Dialoglar ---------- */}
      <ProductSearchDialog open={dialog === 'search'} onClose={closeDialog} onPick={addLine} />
      <CustomerDialog
        open={dialog === 'customer'}
        onClose={closeDialog}
        onPick={(c) => {
          cart.setCustomer(c)
          closeDialog()
        }}
      />
      <ApproverDialog
        open={dialog === 'approve'}
        onClose={closeDialog}
        onApprove={(a) => {
          cart.setApprover(a)
          closeDialog()
        }}
      />
      <MarkingDialog
        line={markingLine}
        onClose={() => {
          setMarkingLine(null)
          focusScan()
        }}
        onSave={(codes) => {
          if (markingLine) cart.update(markingLine.key, { marking_codes: codes })
          setMarkingLine(null)
          focusScan()
        }}
      />
      <PaymentDialog open={dialog === 'pay'} cart={cart} shiftId={shift.id} onClose={closeDialog} onDone={onSaleDone} />
      <ReturnDialog open={dialog === 'return'} shiftId={shift.id} onClose={closeDialog} />
      <CashOpDialog open={dialog === 'cashop'} shiftId={shift.id} onClose={closeDialog} />
      <DebtPaymentDialog open={dialog === 'debt'} shiftId={shift.id} onClose={closeDialog} />
      <XReportDrawer open={dialog === 'x'} shiftId={shift.id} onClose={closeDialog} />
      <HistoryDrawer open={dialog === 'history'} shiftId={shift.id} onClose={closeDialog} onShow={setReceipt} />
      <CloseShiftDialog open={dialog === 'close'} shift={shift} onClose={closeDialog} onClosed={onShiftClosed} />
      <ReceiptModal
        sale={receipt}
        onClose={() => setReceipt(null)}
        onNext={
          dialog === null && markingLine === null
            ? (c, submit) => {
                setReceipt(null)
                if (submit) void scan(c)
                else setCode(c)
              }
            : undefined
        }
      />
    </div>
  )
}

function Row({ label, children }: { label: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="pos-row">
      <span className="pos-muted">{label}</span>
      <span>{children}</span>
    </div>
  )
}

/* =============================== Yordamchi oynalar =============================== */

/**
 * Chek oynasi. Skaner "kod + Enter" yuboradi: oyna ochiq turganda kelgan belgilar yig'iladi va
 * Enter bilan yangi chekka skan qilinadi (chop etilmaydi). Bo'sh Enter — chop etish.
 * Qo'lda yozilsa (belgilar orasida pauza), oyna yopilib, yozilgani skan maydoniga o'tadi.
 */
function ReceiptModal({
  sale,
  onClose,
  onNext,
}: {
  sale: Sale | null
  onClose: () => void
  /** Berilmasa (masalan, tarixdan ochilgan chek) — belgilar e'tiborsiz, Enter faqat chop etadi. */
  onNext?: (code: string, submit: boolean) => void
}) {
  const change = sale ? sale.payments.reduce((s, p) => s + num(p.change_amount), 0) : 0
  const nextRef = useRef(onNext)
  useEffect(() => {
    nextRef.current = onNext
  })
  useEffect(() => {
    if (!sale) return
    let buffer = ''
    let idle: ReturnType<typeof setTimeout> | undefined
    const flush = (submit: boolean) => {
      const code = buffer
      buffer = ''
      clearTimeout(idle)
      nextRef.current?.(code, submit)
    }
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Enter') {
        e.preventDefault()
        if (buffer) flush(true)
        else window.print()
      } else if (nextRef.current && e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
        e.preventDefault()
        buffer += e.key
        clearTimeout(idle)
        idle = setTimeout(() => flush(false), 300)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => {
      clearTimeout(idle)
      window.removeEventListener('keydown', onKey)
    }
  }, [sale])
  return (
    <Modal
      open={!!sale}
      title={sale ? `Chek ${sale.number}` : ''}
      width={420}
      onCancel={onClose}
      destroyOnHidden
      footer={
        <Space>
          <Button onClick={onClose}>Yangi chek (Esc)</Button>
          <Button type="primary" icon={<PrinterOutlined />} onClick={() => window.print()}>
            Chop etish (Enter)
          </Button>
        </Space>
      }
    >
      {sale && (
        <>
          {change > 0 && (
            <Result
              status="success"
              style={{ padding: '8px 0 16px' }}
              title={<span style={{ fontSize: 28 }}>Qaytim: {fmtMoney(change)}</span>}
            />
          )}
          <div className="receipt-preview">
            <Receipt sale={sale} printable />
          </div>
        </>
      )}
    </Modal>
  )
}

function XReportDrawer({ open, shiftId, onClose }: { open: boolean; shiftId: number; onClose: () => void }) {
  const { data, isFetching } = useQuery({
    queryKey: ['pos-x', shiftId, open],
    queryFn: () => api.get<ShiftReport>(`shifts/${shiftId}/report/`).then((r) => r.data),
    enabled: open,
  })
  return (
    <Drawer open={open} width={820} title="X-hisobot" onClose={onClose} destroyOnHidden>
      {isFetching && !data ? <Spin /> : data && <ShiftReportView report={data} />}
    </Drawer>
  )
}

function HistoryDrawer({
  open,
  shiftId,
  onClose,
  onShow,
}: {
  open: boolean
  shiftId: number
  onClose: () => void
  onShow: (s: Sale) => void
}) {
  const { data, isFetching } = useQuery({
    queryKey: ['pos-history', shiftId, open],
    queryFn: () => api.get('sales/', { params: { shift: shiftId, page_size: 100 } }).then((r) => toArray<SaleListItem>(r.data)),
    enabled: open,
  })
  const show = async (id: number) => {
    try {
      const { data } = await api.get<Sale>(`sales/${id}/`)
      onClose()
      onShow(data)
    } catch (e) {
      showError(e)
    }
  }
  return (
    <Drawer open={open} width={640} title="Smenadagi cheklar" onClose={onClose} destroyOnHidden>
      <Table
        size="small"
        rowKey="id"
        loading={isFetching}
        dataSource={data ?? []}
        pagination={false}
        onRow={(r) => ({ onClick: () => show(r.id), style: { cursor: 'pointer' } })}
        columns={[
          { title: 'Chek', dataIndex: 'number' },
          { title: 'Vaqt', dataIndex: 'created_at', render: (v) => fmtDateTime(v).slice(11) },
          { title: 'Mijoz', dataIndex: 'customer_name', render: (v) => v ?? '—' },
          { title: 'Summa', dataIndex: 'total_amount', align: 'right', render: (v) => <Money value={v} /> },
          {
            title: '',
            dataIndex: 'status',
            render: (v, r) =>
              v === 'cancelled' ? (
                <Tag color="red">bekor</Tag>
              ) : v === 'returned' ? (
                <Tag color="purple">qaytarilgan</Tag>
              ) : v === 'partially_returned' ? (
                <Tag color="gold">qisman qaytarilgan</Tag>
              ) : num(r.debt_amount) > 0 ? (
                <Tag color="orange">nasiya</Tag>
              ) : null,
          },
        ]}
      />
    </Drawer>
  )
}

function CloseShiftDialog({ open, shift, onClose, onClosed }: { open: boolean; shift: Shift; onClose: () => void; onClosed: () => void }) {
  const [report, setReport] = useState<ShiftReport | null>(null)
  const [z, setZ] = useState<ShiftReport | null>(null)
  useEffect(() => {
    if (!open) return
    api
      .get<ShiftReport>(`shifts/${shift.id}/report/`)
      .then((r) => setReport(r.data))
      .catch((e) => {
        showError(e)
        onClose()
      })
  }, [open]) // eslint-disable-line react-hooks/exhaustive-deps
  const initial = useMemo(() => ({ actual: {} as Record<string, string> }), [])
  return (
    <>
      <FormModal<{ actual: Record<string, string>; note?: string }>
        open={open && !!report}
        title={`Smenani yopish #${shift.id}`}
        width={720}
        okText="Smenani yopish"
        okDanger
        initialValues={initial}
        onClose={onClose}
        onSubmit={async (v) => {
          const { data } = await api.post<ShiftReport>(`shifts/${shift.id}/close/`, { actual: v.actual ?? {}, note: v.note ?? '' })
          setZ(data)
        }}
      >
        {report && <CloseShiftForm report={report} />}
      </FormModal>
      <Drawer
        open={!!z}
        width={820}
        title="Z-hisobot"
        onClose={() => {
          setZ(null)
          onClosed()
        }}
        extra={
          <Button icon={<PrinterOutlined />} onClick={() => window.print()}>
            Chop etish
          </Button>
        }
      >
        {z && <ShiftReportView report={z} />}
      </Drawer>
    </>
  )
}


/** Admin panelga havola; faqat kassir uchun esa — tizimdan chiqish. */
function AdminOrLogout() {
  const { cashierOnly, logout } = useAuth()
  const navigate = useNavigate()
  return cashierOnly ? (
    <Button type="link" danger icon={<LogoutOutlined />} onClick={logout}>
      Chiqish
    </Button>
  ) : (
    <Button type="link" onClick={() => navigate('/')}>
      Admin panel
    </Button>
  )
}
