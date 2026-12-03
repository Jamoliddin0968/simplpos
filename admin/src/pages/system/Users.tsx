import { Col, Form, Input, Row, Switch, Tag } from 'antd'
import type { Role, User } from '../../api/types'
import { CrudPage } from '../../components/CrudPage'
import { ActiveTag } from '../../components/display'
import { BoolSelect, RefSelect } from '../../components/inputs'
import { fmtDateTime } from '../../lib/format'

export default function Users() {
  return (
    <CrudPage<User>
      title="Foydalanuvchilar"
      entity="Foydalanuvchi"
      url="users/"
      writePerm="user.manage"
      deletePerm={false}
      searchable
      filters={(t) => (
        <>
          <RefSelect<Role> url="roles/" allowClear placeholder="Rol" getLabel={(r) => r.name} onChange={(v) => t.setFilter('role', v)} />
          <BoolSelect placeholder="Holati" yes="Faol" no="Nofaol" value={t.filters.is_active} onChange={(v) => t.setFilter('is_active', v)} />
        </>
      )}
      columns={[
        { title: 'Login', dataIndex: 'username' },
        { title: 'F.I.Sh.', dataIndex: 'full_name' },
        { title: 'Telefon', dataIndex: 'phone' },
        {
          title: 'Rol',
          dataIndex: 'role_name',
          render: (v, r) => (r.is_superuser ? <Tag color="red">Superadmin</Tag> : v ? <Tag color="blue">{v}</Tag> : '—'),
        },
        { title: 'PIN', dataIndex: 'has_pin', render: (v) => (v ? <Tag color="green">O'rnatilgan</Tag> : '—') },
        { title: 'Oxirgi kirish', dataIndex: 'last_login', render: fmtDateTime },
        { title: 'Holati', dataIndex: 'is_active', render: (v) => <ActiveTag active={v} /> },
      ]}
      initialValues={{ is_active: true }}
      toForm={(u) => ({ username: u.username, full_name: u.full_name, phone: u.phone, role: u.role, is_active: u.is_active })}
      fromForm={(v) => {
        const out: Record<string, unknown> = {
          username: v.username,
          full_name: v.full_name ?? '',
          phone: v.phone ?? '',
          role: v.role ?? null,
          is_active: !!v.is_active,
        }
        if (v.password) out.password = v.password
        if (v.pin) out.pin = v.pin
        return out
      }}
      form={({ record }) => (
        <Row gutter={12}>
          <Col span={12}>
            <Form.Item name="username" label="Login" rules={[{ required: true }]}>
              <Input autoComplete="off" />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="full_name" label="F.I.Sh.">
              <Input />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="phone" label="Telefon">
              <Input />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="role" label="Rol">
              <RefSelect<Role> url="roles/" allowClear getLabel={(r) => r.name} />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item
              name="password"
              label={record ? 'Yangi parol' : 'Parol'}
              extra={record ? "O'zgartirmaslik uchun bo'sh qoldiring" : undefined}
              rules={[{ required: !record, message: 'Parol majburiy' }, { min: 6, message: 'Kamida 6 ta belgi' }]}
            >
              <Input.Password autoComplete="new-password" />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item
              name="pin"
              label={record?.has_pin ? 'Yangi PIN' : 'PIN (kassa uchun)'}
              extra="4–8 ta raqam. Bo'sh — o'zgarmaydi"
              rules={[{ pattern: /^\d{4,8}$/, message: '4–8 ta raqam' }]}
            >
              <Input.Password autoComplete="new-password" inputMode="numeric" maxLength={8} />
            </Form.Item>
          </Col>
          <Col span={12}>
            <Form.Item name="is_active" label="Faol" valuePropName="checked">
              <Switch />
            </Form.Item>
          </Col>
        </Row>
      )}
    />
  )
}
