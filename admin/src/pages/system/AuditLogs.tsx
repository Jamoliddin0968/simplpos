import { Input, Table, Tag, Typography } from 'antd'
import type { AuditLog, User } from '../../api/types'
import { DateRangeFilter, RemoteSelect } from '../../components/inputs'
import { Page, Toolbar } from '../../components/Page'
import { useTable } from '../../hooks/useTable'
import { fmtDateTime } from '../../lib/format'

const ACTION_COLOR: Record<string, string> = {
  create: 'green',
  update: 'blue',
  delete: 'red',
  cancel: 'red',
  login: 'default',
}

function Json({ value }: { value: unknown }) {
  if (value === null || value === undefined || (typeof value === 'object' && !Object.keys(value as object).length))
    return <Typography.Text type="secondary">—</Typography.Text>
  return <pre style={{ margin: 0, fontSize: 12, maxWidth: 520, whiteSpace: 'pre-wrap' }}>{JSON.stringify(value, null, 2)}</pre>
}

export default function AuditLogs() {
  const t = useTable<AuditLog>('audit-logs/')
  return (
    <Page title="Audit jurnali">
      <Toolbar>
        <RemoteSelect<User> url="users/" allowClear placeholder="Foydalanuvchi" getLabel={(u) => u.full_name || u.username} onChange={(v) => t.setFilter('user', v)} />
        <Input allowClear placeholder="Amal (create, update, cancel...)" style={{ width: 220 }} onChange={(e) => t.setFilter('action', e.target.value || undefined)} />
        <Input allowClear placeholder="Obyekt turi (masalan, Sale)" style={{ width: 220 }} onChange={(e) => t.setFilter('entity_type', e.target.value || undefined)} />
        <DateRangeFilter onChange={(a, b) => t.setFilters({ created_at__date__gte: a, created_at__date__lte: b })} />
      </Toolbar>
      <Table<AuditLog>
        {...t.tableProps}
        expandable={{
          rowExpandable: (r) => !!r.old_values || !!r.new_values,
          expandedRowRender: (r) => (
            <div style={{ display: 'flex', gap: 24, flexWrap: 'wrap' }}>
              <div>
                <Typography.Text strong>Eski qiymatlar</Typography.Text>
                <Json value={r.old_values} />
              </div>
              <div>
                <Typography.Text strong>Yangi qiymatlar</Typography.Text>
                <Json value={r.new_values} />
              </div>
            </div>
          ),
        }}
        columns={[
          { title: 'Vaqt', dataIndex: 'created_at', render: fmtDateTime },
          { title: 'Foydalanuvchi', dataIndex: 'user_name', render: (v) => v ?? '—' },
          { title: 'Amal', dataIndex: 'action', render: (v) => <Tag color={ACTION_COLOR[v] ?? 'purple'}>{v}</Tag> },
          { title: 'Obyekt', render: (_, r) => `${r.entity_type}${r.entity_id ? ` #${r.entity_id}` : ''}` },
          { title: 'IP', dataIndex: 'ip_address', render: (v) => v ?? '—' },
        ]}
      />
    </Page>
  )
}
