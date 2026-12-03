/**
 * Modal ochilish animatsiyasi tugagach, eng ustdagi oynadagi birinchi maydonga kursor qo'yadi.
 * antd Modal ochilganda fokusni o'z konteyneriga oladi, shuning uchun `autoFocus` doim ham
 * ishlamaydi — `afterOpenChange={focusFirstField}` sifatida ishlating.
 */
export function focusFirstField(open: boolean) {
  if (!open) return
  const wraps = [...document.querySelectorAll<HTMLElement>('.ant-modal-wrap')].filter(
    (w) => getComputedStyle(w).display !== 'none',
  )
  const top = wraps[wraps.length - 1]
  if (!top || top.contains(document.activeElement) && document.activeElement?.tagName === 'INPUT') return
  const el = top.querySelector<HTMLInputElement>(
    '.ant-modal-body input:not([disabled]):not([readonly]):not([type="radio"]):not([type="checkbox"]):not([type="hidden"]), .ant-modal-body textarea:not([disabled])',
  )
  el?.focus()
  if (el && 'select' in el) el.select()
}
