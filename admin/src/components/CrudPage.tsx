import { DeleteOutlined, EditOutlined, PlusOutlined } from '@ant-design/icons'
import { useQueryClient } from '@tanstack/react-query'
import { Button, Popconfirm, Space, Table, Tooltip, type FormInstance } from 'antd'
import type { ColumnsType } from 'antd/es/table'
import { useState, type ReactNode } from 'react'
import { api } from '../api/client'
import { useAuth, type Perm } from '../auth/AuthContext'
import { useTable, type TableState, type UseTableOptions } from '../hooks/useTable'
import { fb, run } from '../lib/feedback'
import { FormModal } from './FormModal'
import { SearchBox } from './inputs'
import { Page, Toolbar } from './Page'

/* eslint-disable @typescript-eslint/no-explicit-any */
export interface CrudPageProps<T extends { id: number }> {
  title: string
  /** Modal sarlavhasi uchun birlik nomi ("Birlik"). */
  entity: string
  url: string
  columns: ColumnsType<T>
  form: (ctx: { record?: T; form: FormInstance }) => ReactNode
  writePerm?: Perm
  /** false — o'chirish tugmasi yo'q. */
  deletePerm?: Perm | false
  toForm?: (r: T) => Record<string, any>
  fromForm?: (v: Record<string, any>, r?: T) => Record<string, any>
  initialValues?: Record<string, any>
  filters?: (t: TableState<T>) => ReactNode
  searchable?: boolean
  modalWidth?: number
  tableOptions?: UseTableOptions
  rowActions?: (r: T, t: TableState<T>) => ReactNode
  extra?: ReactNode
  /** Jadvalga berishdan oldin qatorlarni o'zgartirish (masalan, daraxt). */
  mapRows?: (rows: T[], search: string) => T[]
}

export function CrudPage<T extends { id: number }>(p: CrudPageProps<T>) {
  const { can } = useAuth()
  const qc = useQueryClient()
  const t = useTable<T>(p.url, p.tableOptions)
  const [editing, setEditing] = useState<T | null | undefined>(undefined) // undefined=yopiq, null=yangi
  const canWrite = can(p.writePerm)
  const canDelete = p.deletePerm !== false && can(p.deletePerm ?? p.writePerm)

  const refresh = () => qc.invalidateQueries()

  const actionCol: ColumnsType<T> =
    canWrite || canDelete || p.rowActions
      ? [
          {
            title: '',
            key: '_actions',
            fixed: 'right',
            width: 1,
            render: (_: unknown, r: T) => (
              <Space size={4}>
                {p.rowActions?.(r, t)}
                {canWrite && (
                  <Tooltip title="Tahrirlash">
                    <Button size="small" icon={<EditOutlined />} onClick={() => setEditing(r)} />
                  </Tooltip>
                )}
                {canDelete && (
                  <Popconfirm
                    title="O'chirilsinmi?"
                    okText="Ha"
                    cancelText="Yo'q"
                    onConfirm={() => run(() => api.delete(`${p.url}${r.id}/`), "O'chirildi").then((ok) => { if (ok) void refresh() })}
                  >
                    <Button size="small" danger icon={<DeleteOutlined />} />
                  </Popconfirm>
                )}
              </Space>
            ),
          },
        ]
      : []

  return (
    <Page
      title={p.title}
      extra={
        <>
          {p.extra}
          {canWrite && (
            <Button type="primary" icon={<PlusOutlined />} onClick={() => setEditing(null)}>
              Qo'shish
            </Button>
          )}
        </>
      }
    >
      {(p.searchable || p.filters) && (
        <Toolbar>
          {p.searchable && <SearchBox onSearch={t.setSearch} />}
          {p.filters?.(t)}
        </Toolbar>
      )}
      <Table<T>
        {...t.tableProps}
        dataSource={p.mapRows ? p.mapRows(t.rows, t.search) : t.rows}
        columns={[...p.columns, ...actionCol]}
      />
      <FormModal
        open={editing !== undefined}
        title={editing ? `${p.entity}: tahrirlash` : `${p.entity}: yangi`}
        width={p.modalWidth}
        onClose={() => setEditing(undefined)}
        initialValues={editing ? (p.toForm ? p.toForm(editing) : (editing as Record<string, any>)) : p.initialValues}
        onSubmit={async (values) => {
          const payload = p.fromForm ? p.fromForm(values, editing ?? undefined) : values
          if (editing) await api.patch(`${p.url}${editing.id}/`, payload)
          else await api.post(p.url, payload)
          fb.message.success('Saqlandi')
          await refresh()
        }}
      >
        {(form) => p.form({ record: editing ?? undefined, form })}
      </FormModal>
    </Page>
  )
}
