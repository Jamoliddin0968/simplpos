import { Alert, Button, Col, DatePicker, Divider, Input, Modal, Row, Space, Statistic, Typography } from 'antd'
import { isAxiosError } from 'axios'
import dayjs, { type Dayjs } from 'dayjs'
import { useEffect, useMemo, useRef, useState } from 'react'
import { api } from '../../api/client'
import type { PaymentMethod, Sale } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { MoneyInput, type NumInputRef } from '../../components/inputs'
import { useRefList } from '../../hooks/useTable'
import { showError } from '../../lib/feedback'
import { fmtMoney, num, toApiDate } from '../../lib/format'
import { TOTAL_CHANGED_TEXT, type Cart } from './useCart'

const r2 = (v: number) => Math.round(v * 100) / 100

function checkoutKey() {
  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6] & 0x0f) | 0x40
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('')
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join('-')
}

/**
 * Aralash to'lov: har bir usulga summa. Naqd uchun "berilgan pul" kiritiladi — qaytim hisoblanadi.
 * To'lanmagan qoldiq nasiyaga yoziladi (mijoz tanlangan bo'lishi shart).
 */
export function PaymentDialog({
  open,
  cart,
  shiftId,
  onClose,
  onDone,
}: {
  open: boolean
  cart: Cart
  shiftId: number
  onClose: () => void
  onDone: (sale: Sale) => void
}) {
  const { can } = useAuth()
  const { data: methodsRaw, isPending: methodsLoading, isError: methodsError, refetch: reloadMethods } = useRefList<PaymentMethod>('payment-methods/')
  const methods = useMemo(() => (methodsRaw ?? []).filter((m) => m.is_active), [methodsRaw])
  const cashMethod = methods.find((m) => m.type === 'cash')
  const methodsReady = !methodsLoading && !methodsError
  const total = num(cart.quote?.total)

  const [cashGiven, setCashGiven] = useState<string>('')
  const [amounts, setAmounts] = useState<Record<number, string>>({})
  const [refs, setRefs] = useState<Record<number, string>>({})
  const [dueDate, setDueDate] = useState<Dayjs | null>(null)
  const [saving, setSaving] = useState(false)
  const cashRef = useRef<NumInputRef>(null)
  const submitting = useRef(false)
  const attempt = useRef<{ payload: string; key: string } | null>(null)

  useEffect(() => {
    if (!open) return
    setCashGiven(String(total))
    setAmounts({})
    setRefs({})
    const days = cart.customer?.default_debt_days
    setDueDate(days ? dayjs().add(days, 'day') : null)
    // afterOpenChange animatsiyadan keyin fokuslaydi; bu — zaxira (animatsiya sekin bo'lsa)
    const t = setTimeout(() => cashRef.current?.select(), 350)
    return () => clearTimeout(t)
  }, [open]) // eslint-disable-line react-hooks/exhaustive-deps

  const nonCash = methods.filter((m) => m.id !== cashMethod?.id)
  const nonCashSum = r2(nonCash.reduce((s, m) => s + num(amounts[m.id]), 0))
  const given = cashMethod ? num(cashGiven) : 0
  const cashApplied = cashMethod ? r2(Math.max(0, Math.min(given, total - nonCashSum))) : 0
  const change = r2(Math.max(0, given - cashApplied))
  const paid = r2(nonCashSum + cashApplied)
  const debt = r2(Math.max(0, total - paid))
  const overpaid = nonCashSum > total

  const setOnly = (methodId: number | 'cash') => {
    if (methodId === 'cash') {
      setAmounts({})
      setCashGiven(String(total))
    } else {
      setCashGiven('0')
      setAmounts({ [methodId]: String(total) })
    }
  }

  const debtProblem = (() => {
    if (debt <= 0) return null
    if (!cart.customer) return 'Nasiya uchun mijozni tanlang (yoki to\'liq to\'lang).'
    if (!can('sale.debt')) return "Nasiya berishga ruxsatingiz yo'q."
    return null
  })()

  const missingRef = nonCash.find((m) => m.requires_reference && num(amounts[m.id]) > 0 && !refs[m.id]?.trim())

  const submit = async () => {
    if (submitting.current || !methodsReady || !cart.quote || overpaid || debtProblem || missingRef) return
    submitting.current = true
    setSaving(true)
    try {
      const payments = [
        ...nonCash
          .filter((m) => num(amounts[m.id]) > 0)
          .map((m) => ({ payment_method_id: m.id, amount: String(num(amounts[m.id])), transaction_ref: refs[m.id] || '' })),
        ...(cashMethod && cashApplied > 0
          ? [{ payment_method_id: cashMethod.id, amount: String(cashApplied), received_amount: String(given) }]
          : []),
      ]
      const payload = {
        shift_id: shiftId,
        items: cart.payloadItems(),
        customer_id: cart.customer?.id ?? null,
        receipt_discount: String(cart.receiptDiscount || 0),
        approver_username: cart.approver?.username || undefined,
        approver_pin: cart.approver?.pin || undefined,
        payments,
        debt_due_date: debt > 0 ? toApiDate(dueDate) : undefined,
      }
      const signature = JSON.stringify(payload)
      if (attempt.current && attempt.current.payload !== signature) {
        showError(new Error("Oldingi sotuv natijasi noma'lum. Avval o'sha ma'lumotlar bilan qayta yuboring."))
        return
      }
      attempt.current ??= { payload: signature, key: checkoutKey() }
      // expected_total — kassir ko'rgan summa: narx o'zgargan bo'lsa server farqni nasiyaga aylantirmaydi, xato qaytaradi.
      // Imzoga kirmaydi: qayta yuborishda quote yangilangan bo'lsa ham o'sha chek qayta yuboriladi.
      const { data } = await api.post<Sale>('sales/', {
        ...payload,
        expected_total: String(cart.quote.total),
        idempotency_key: attempt.current.key,
      })
      attempt.current = null
      onDone(data)
    } catch (e) {
      if (isAxiosError(e) && e.response && [400, 403, 404, 422].includes(e.response.status)) {
        attempt.current = null
        // Narx o'zgargan: yangi summani ko'rsatamiz, kassir qayta tasdiqlaydi
        if (JSON.stringify(e.response.data ?? '').includes(TOTAL_CHANGED_TEXT)) cart.requote()
      }
      showError(e)
    } finally {
      submitting.current = false
      setSaving(false)
    }
  }

  return (
    <Modal
      open={open}
      title="To'lov"
      width={620}
      onCancel={() => { if (!submitting.current) onClose() }}
      afterOpenChange={(o) => o && cashRef.current?.select()}
      destroyOnHidden
      maskClosable={false}
      footer={
        <Space>
          <Button disabled={saving} onClick={onClose}>Bekor (Esc)</Button>
          <Button
            type="primary"
            size="large"
            loading={saving}
            disabled={!methodsReady || !!debtProblem || overpaid || !!missingRef || !cart.quote}
            onClick={submit}
          >
            {debt > 0 ? `Nasiya bilan yakunlash` : 'Yakunlash'} (Enter)
          </Button>
        </Space>
      }
    >
      <div
        onKeyDown={(e) => {
          if (e.key === 'Enter') {
            e.preventDefault()
            submit()
          }
        }}
      >
        {methodsLoading && <Alert type="info" message="To‘lov usullari yuklanmoqda…" />}
        {methodsError && <Alert
          type="error"
          message="To‘lov usullarini yuklab bo‘lmadi."
          action={<Button size="small" onClick={() => reloadMethods()}>Qayta urinish</Button>}
        />}
        {methodsReady && methods.length === 0 && <Alert type="warning" message="Faol to‘lov usuli yo‘q." />}
        <Row gutter={16} style={{ marginBottom: 12 }}>
          <Col span={8}>
            <Statistic title="To'lanadi" value={fmtMoney(total)} valueStyle={{ fontSize: 22, fontWeight: 600 }} />
          </Col>
          <Col span={8}>
            <Statistic title="Qaytim" value={fmtMoney(change)} valueStyle={{ fontSize: 22, color: change > 0 ? '#389e0d' : undefined }} />
          </Col>
          <Col span={8}>
            <Statistic title="Nasiya" value={fmtMoney(debt)} valueStyle={{ fontSize: 22, color: debt > 0 ? '#cf1322' : undefined }} />
          </Col>
        </Row>

        <Space wrap style={{ marginBottom: 12 }}>
          {cashMethod && <Button onClick={() => setOnly('cash')}>Hammasi naqd</Button>}
          {nonCash.map((m) => (
            <Button key={m.id} onClick={() => setOnly(m.id)}>
              Hammasi {m.name}
            </Button>
          ))}
        </Space>

        {cashMethod && (
          <Row gutter={12} align="middle" style={{ marginBottom: 8 }}>
            <Col span={8}>
              <Typography.Text strong>{cashMethod.name} (berilgan pul)</Typography.Text>
            </Col>
            <Col span={16}>
              <MoneyInput size="large" value={cashGiven} onChange={(v) => setCashGiven(v ?? '')} ref={cashRef} />
            </Col>
          </Row>
        )}
        {nonCash.map((m) => (
          <Row gutter={12} align="middle" style={{ marginBottom: 8 }} key={m.id}>
            <Col span={8}>
              <Typography.Text>{m.name}</Typography.Text>
            </Col>
            <Col span={m.requires_reference ? 8 : 16}>
              <MoneyInput value={amounts[m.id] ?? ''} onChange={(v) => setAmounts((a) => ({ ...a, [m.id]: v ?? '' }))} />
            </Col>
            {m.requires_reference && (
              <Col span={8}>
                <Input
                  placeholder="Tranzaksiya raqami"
                  value={refs[m.id] ?? ''}
                  onChange={(e) => setRefs((r) => ({ ...r, [m.id]: e.target.value }))}
                  status={num(amounts[m.id]) > 0 && !refs[m.id]?.trim() ? 'error' : undefined}
                />
              </Col>
            )}
          </Row>
        ))}

        {debt > 0 && (
          <>
            <Divider style={{ margin: '12px 0' }} />
            {cart.customer && (
              <Row gutter={12} align="middle">
                <Col span={8}>Nasiya muddati</Col>
                <Col span={16}>
                  <DatePicker
                    value={dueDate}
                    onChange={setDueDate}
                    format="DD.MM.YYYY"
                    style={{ width: '100%' }}
                    disabledDate={(d) => d.isBefore(dayjs(), 'day')}
                  />
                </Col>
              </Row>
            )}
            {cart.customer && (
              <Typography.Paragraph type="secondary" style={{ marginTop: 8, marginBottom: 0 }}>
                {cart.customer.full_name}: joriy qarz {fmtMoney(cart.customer.debt_balance)}
                {cart.customer.debt_limit !== null && `, limit ${fmtMoney(cart.customer.debt_limit)}`}
              </Typography.Paragraph>
            )}
          </>
        )}
        {debtProblem && <Alert type="warning" showIcon style={{ marginTop: 12 }} message={debtProblem} />}
        {overpaid && <Alert type="error" showIcon style={{ marginTop: 12 }} message="Naqdsiz to'lovlar chek summasidan oshib ketdi." />}
        {missingRef && <Alert type="warning" showIcon style={{ marginTop: 12 }} message={`${missingRef.name} uchun tranzaksiya raqamini kiriting.`} />}
      </div>
    </Modal>
  )
}
