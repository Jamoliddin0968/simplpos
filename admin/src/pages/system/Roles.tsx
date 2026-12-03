import { Button, Card, Checkbox, Col, Form, Input, InputNumber, Row, Space, Tag, Typography } from 'antd'
import type { Permission, Role } from '../../api/types'
import { useAuth } from '../../auth/AuthContext'
import { CrudPage } from '../../components/CrudPage'
import { useRefList } from '../../hooks/useTable'

function PermissionChecklist({ value = [], onChange }: { value?: string[]; onChange?: (v: string[]) => void }) {
  const { data } = useRefList<Permission>('permissions/')
  const groups = (data ?? []).reduce<Record<string, Permission[]>>((m, p) => {
    ;(m[p.group] ??= []).push(p)
    return m
  }, {})
  const set = new Set(value)
  const toggle = (codes: string[], on: boolean) => {
    const next = new Set(value)
    codes.forEach((c) => (on ? next.add(c) : next.delete(c)))
    onChange?.([...next])
  }
  return (
    <>
      <Space style={{ marginBottom: 8 }}>
        <Button size="small" onClick={() => onChange?.((data ?? []).map((p) => p.code))}>
          Hammasini belgilash
        </Button>
        <Button size="small" onClick={() => onChange?.([])}>
          Tozalash
        </Button>
        <Typography.Text type="secondary">{value.length} ta tanlangan</Typography.Text>
      </Space>
      <Row gutter={[12, 12]}>
        {Object.entries(groups).map(([group, perms]) => {
          const codes = perms.map((p) => p.code)
          const checked = codes.filter((c) => set.has(c)).length
          return (
            <Col xs={24} md={12} key={group}>
              <Card
                size="small"
                title={
                  <Checkbox
                    checked={checked === codes.length}
                    indeterminate={checked > 0 && checked < codes.length}
                    onChange={(e) => toggle(codes, e.target.checked)}
                  >
                    {group}
                  </Checkbox>
                }
              >
                <Space direction="vertical" size={2}>
                  {perms.map((p) => (
                    <Checkbox key={p.code} checked={set.has(p.code)} onChange={(e) => toggle([p.code], e.target.checked)}>
                      {p.name}{' '}
                      <Typography.Text type="secondary" style={{ fontSize: 12 }}>
                        ({p.code})
                      </Typography.Text>
                    </Checkbox>
                  ))}
                </Space>
              </Card>
            </Col>
          )
        })}
      </Row>
    </>
  )
}

export default function Roles() {
  const { can } = useAuth()
  return (
    <CrudPage<Role>
      title="Rollar"
      entity="Rol"
      url="roles/"
      writePerm="role.manage"
      modalWidth={900}
      columns={[
        {
          title: 'Nomi',
          dataIndex: 'name',
          render: (v, r) => (
            <Space>
              {v}
              {r.is_system && <Tag>Tizim</Tag>}
            </Space>
          ),
        },
        { title: 'Maks. chegirma', dataIndex: 'max_discount_percent', render: (v) => `${Number(v)}%` },
        { title: 'Ruxsatlar', dataIndex: 'permissions', render: (v: string[]) => `${v.length} ta` },
        { title: 'Foydalanuvchilar', dataIndex: 'users_count' },
      ]}
      initialValues={{ max_discount_percent: '0', permissions: [] }}
      toForm={(r) => ({ ...r, max_discount_percent: String(Number(r.max_discount_percent)) })}
      fromForm={(v) => ({ name: v.name, max_discount_percent: v.max_discount_percent ?? '0', permissions: v.permissions ?? [] })}
      form={() => (
        <>
          <Row gutter={12}>
            <Col span={16}>
              <Form.Item name="name" label="Nomi" rules={[{ required: true }]}>
                <Input />
              </Form.Item>
            </Col>
            <Col span={8}>
              <Form.Item name="max_discount_percent" label="Maksimal chegirma, %" rules={[{ required: true }]}>
                <InputNumber<string> stringMode min="0" max="100" style={{ width: '100%' }} />
              </Form.Item>
            </Col>
          </Row>
          {can('role.manage') && (
            <Form.Item name="permissions" label="Ruxsatlar">
              <PermissionChecklist />
            </Form.Item>
          )}
        </>
      )}
    />
  )
}
