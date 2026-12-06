import { Select, type SelectProps } from 'antd'
import type { Batch } from '../../api/types'
import { useRefList } from '../../hooks/useTable'
import { fmtDate, fmtQty } from '../../lib/format'

/** Tanlangan tovarning qoldig'i bor partiyalari. `supplierId`/`purchaseId` — faqat shu kirimdan kelganlari. */
export function BatchSelect({
  productId,
  supplierId,
  purchaseId,
  ...rest
}: Omit<SelectProps, 'options'> & { productId?: number; supplierId?: number; purchaseId?: number }) {
  const { data, isFetching } = useRefList<Batch>(
    'batches/',
    { product: productId, available: 'true', supplier: supplierId, purchase: purchaseId },
    !!productId,
  )
  return (
    <Select
      placeholder={productId ? 'Partiya' : 'Avval tovarni tanlang'}
      disabled={!productId}
      loading={isFetching}
      style={{ minWidth: 240 }}
      options={(data ?? []).map((b) => ({
        value: b.id,
        label: `#${b.id}${b.batch_number ? ` · ${b.batch_number}` : ''} · qoldiq ${fmtQty(b.remaining_quantity)}${b.expiry_date ? ` · ${fmtDate(b.expiry_date)}` : ''}`,
      }))}
      {...rest}
    />
  )
}
