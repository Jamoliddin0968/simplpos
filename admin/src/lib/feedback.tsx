import { App, message as staticMessage, Modal } from 'antd'
import type { FormInstance } from 'antd'
import type { MessageInstance } from 'antd/es/message/interface'
import type { HookAPI as ModalHookAPI } from 'antd/es/modal/useModal'
import { isAxiosError } from 'axios'

/** antd App kontekstidagi message/modal — tema va lokal bilan ishlashi uchun. */
export const fb: { message: MessageInstance; modal: ModalHookAPI } = {
  message: staticMessage,
  modal: Modal as unknown as ModalHookAPI,
}

export function FeedbackBridge() {
  const app = App.useApp()
  fb.message = app.message
  fb.modal = app.modal
  return null
}

function flatten(data: unknown, prefix = ''): string[] {
  if (data === null || data === undefined) return []
  if (typeof data === 'string') return [prefix ? `${prefix}: ${data}` : data]
  if (Array.isArray(data)) {
    if (data.every((x) => typeof x === 'string')) return data.map((x) => (prefix ? `${prefix}: ${x}` : x))
    return data.flatMap((x, i) => flatten(x, prefix ? `${prefix}[${i + 1}]` : `${i + 1}-qator`))
  }
  if (typeof data === 'object') {
    return Object.entries(data as Record<string, unknown>).flatMap(([k, v]) => {
      const key = k === 'detail' || k === 'non_field_errors' ? prefix : prefix ? `${prefix}.${k}` : k
      return flatten(v, key)
    })
  }
  return [String(data)]
}

export function errorText(e: unknown): string {
  if (isAxiosError(e)) {
    if (!e.response) return "Server bilan aloqa yo'q. Backend ishlayotganini tekshiring."
    const { status, data } = e.response
    if (status === 403) return (data as { detail?: string })?.detail || "Bu amal uchun ruxsatingiz yo'q."
    if (status === 404) return 'Topilmadi.'
    if (status >= 500) return `Server xatosi (${status}).`
    if (typeof data === 'string') return data.slice(0, 200)
    const lines = flatten(data)
    return lines.length ? lines.join('\n') : `Xatolik (${status}).`
  }
  if (e instanceof Error) return e.message
  return 'Noma\'lum xatolik.'
}

/** Field xatolarini formaga joylaydi. Qaytaradi: hech bo'lmasa bitta field topildimi. */
export function applyFormErrors(form: FormInstance, e: unknown): boolean {
  if (!isAxiosError(e) || e.response?.status !== 400) return false
  const data = e.response.data
  if (!data || typeof data !== 'object' || Array.isArray(data)) return false
  const values = form.getFieldsValue(true) as Record<string, unknown>
  const fields = Object.entries(data as Record<string, unknown>)
    .filter(([k, v]) => k in values && (typeof v === 'string' || (Array.isArray(v) && v.every((x) => typeof x === 'string'))))
    .map(([name, v]) => ({ name, errors: Array.isArray(v) ? (v as string[]) : [v as string] }))
  if (fields.length) form.setFields(fields)
  return fields.length > 0
}

export function showError(e: unknown, form?: FormInstance) {
  if (form) applyFormErrors(form, e)
  fb.message.error({ content: <span style={{ whiteSpace: 'pre-line' }}>{errorText(e)}</span>, duration: 6 })
}

/** Amalni bajarib, natijaga qarab xabar ko'rsatadi. */
export async function run(fn: () => Promise<unknown>, success?: string): Promise<boolean> {
  try {
    await fn()
    if (success) fb.message.success(success)
    return true
  } catch (e) {
    showError(e)
    return false
  }
}
