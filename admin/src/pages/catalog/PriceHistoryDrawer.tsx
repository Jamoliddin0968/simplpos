import { Drawer, Table, Tag } from 'antd'
import type { PriceHistory } from '../../api/types'
import { Money } from '../../components/display'
import { useTable } from '../../hooks/useTable'
import { fmtDateTime, fmtQty } from '../../lib/format'

function HistoryTable({ productId }: { productId: number }) {
  const t = useTable<PriceHistory>(`products/${productId}/price_history/`)
  return (
    <Table<PriceHistory>
      {...t.tableProps}
      size="small"
      columns={[
        { title: 'Sana', dataIndex: 'created_at', render: fmtDateTime },
        { title: 'Qadoq', dataIndex: 'package_name' },
        { title: 'Narx turi', dataIndex: 'price_type_name' },
        { title: 'Min. miqdor', dataIndex: 'min_quantity', render: fmtQty },
        { title: 'Eski narx', dataIndex: 'old_price', align: 'right', render: (v) => <Money value={v} /> },
        { title: 'Yangi narx', dataIndex: 'new_price', align: 'right', render: (v) => (v === null ? <Tag>O'chirildi</Tag> : <Money value={v} strong />) },
        { title: 'Manba', dataIndex: 'source', render: (v) => (v === 'purchase' ? <Tag color="blue">Kirim</Tag> : <Tag>Qo'lda</Tag>) },
        { title: "O'zgartirgan", dataIndex: 'changed_by_name' },
        { title: 'Izoh', dataIndex: 'reason' },
      ]}
    />
  )
}

export function PriceHistoryDrawer({ product, onClose }: { product: { id: number; name: string } | null; onClose: () => void }) {
  return (
    <Drawer open={!!product} onClose={onClose} width={960} title={`Narx tarixi: ${product?.name ?? ''}`} destroyOnHidden>
      {product && <HistoryTable productId={product.id} />}
    </Drawer>
  )
}
