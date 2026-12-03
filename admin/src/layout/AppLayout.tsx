import { LogoutOutlined, MenuFoldOutlined, MenuUnfoldOutlined, ShopOutlined, ShoppingCartOutlined, UserOutlined } from '@ant-design/icons'
import { Avatar, Button, Layout, Menu, Space, Spin, Typography, theme, type MenuProps } from 'antd'
import { Suspense, useMemo, useState } from 'react'
import { Outlet, useLocation, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { MENU } from '../routes'

const { Sider, Header, Content } = Layout

export function AppLayout() {
  const { user, can, logout } = useAuth()
  const navigate = useNavigate()
  const location = useLocation()
  const { token } = theme.useToken()
  const [collapsed, setCollapsed] = useState(() => localStorage.getItem('pos_admin_sider') === '1')

  const items: MenuProps['items'] = useMemo(
    () =>
      MENU.flatMap((g) => {
        if (g.path) return can(g.perm) ? [{ key: g.path, icon: g.icon, label: g.label }] : []
        const children = (g.children ?? []).filter((c) => can(c.perm)).map((c) => ({ key: c.path, label: c.label }))
        return children.length ? [{ key: g.key, icon: g.icon, label: g.label, children }] : []
      }),
    [can],
  )

  // eng uzun mos keladigan menyu yo'li
  const allPaths = MENU.flatMap((g) => (g.path ? [g.path] : (g.children ?? []).map((c) => c.path)))
  const selected =
    allPaths
      .filter((p) => (p === '/' ? location.pathname === '/' : location.pathname.startsWith(p)))
      .sort((a, b) => b.length - a.length)[0] ?? '/'
  const openGroup = MENU.find((g) => g.children?.some((c) => c.path === selected))?.key
  const [openKeys, setOpenKeys] = useState<string[]>(openGroup ? [openGroup] : [])

  const toggle = () => {
    localStorage.setItem('pos_admin_sider', collapsed ? '0' : '1')
    setCollapsed(!collapsed)
  }

  return (
    <Layout style={{ minHeight: '100vh' }}>
      <Sider
        collapsible
        collapsed={collapsed}
        trigger={null}
        width={232}
        theme="dark"
        style={{ position: 'sticky', top: 0, height: '100vh', overflow: 'auto' }}
      >
        <div className="logo" onClick={() => navigate('/')}>
          <ShopOutlined style={{ fontSize: 22 }} />
          {!collapsed && <span>POS Admin</span>}
        </div>
        <Menu
          theme="dark"
          mode="inline"
          items={items}
          selectedKeys={[selected]}
          openKeys={collapsed ? undefined : openKeys}
          onOpenChange={(k) => setOpenKeys(k as string[])}
          onClick={(e) => navigate(e.key)}
        />
      </Sider>
      <Layout>
        <Header
          style={{
            background: token.colorBgContainer,
            padding: '0 16px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            borderBottom: `1px solid ${token.colorBorderSecondary}`,
            position: 'sticky',
            top: 0,
            zIndex: 10,
          }}
        >
          <Button type="text" icon={collapsed ? <MenuUnfoldOutlined /> : <MenuFoldOutlined />} onClick={toggle} />
          <Space>
            {can('sale.create') && (
              <Button type="primary" icon={<ShoppingCartOutlined />} onClick={() => navigate('/pos')}>
                Kassa (POS)
              </Button>
            )}
            <Avatar size="small" icon={<UserOutlined />} style={{ background: token.colorPrimary }} />
            <span>
              <Typography.Text strong>{user?.full_name || user?.username}</Typography.Text>
              <Typography.Text type="secondary" style={{ marginLeft: 8 }}>
                {user?.is_superuser ? 'Superadmin' : user?.role_name}
              </Typography.Text>
            </span>
            <Button
              size="small"
              icon={<LogoutOutlined />}
              onClick={() => {
                logout()
                navigate('/login')
              }}
            >
              Chiqish
            </Button>
          </Space>
        </Header>
        <Content style={{ padding: 20 }}>
          <Suspense fallback={<div style={{ textAlign: 'center', padding: 80 }}><Spin size="large" /></div>}>
            <Outlet />
          </Suspense>
        </Content>
      </Layout>
    </Layout>
  )
}
