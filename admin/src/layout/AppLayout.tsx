import { LogoutOutlined, MenuFoldOutlined, MenuUnfoldOutlined, ShopOutlined, ShoppingCartOutlined, UserOutlined } from '@ant-design/icons'
import { Avatar, Button, Drawer, Grid, Layout, Menu, Space, Spin, Tag, Typography, theme, type MenuProps } from 'antd'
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
  const narrow = Grid.useBreakpoint().md === false
  const [collapsed, setCollapsed] = useState(() => localStorage.getItem('pos_admin_sider') === '1')
  const [navigationOpen, setNavigationOpen] = useState(false)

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
    if (narrow) {
      setNavigationOpen((open) => !open)
      return
    }
    localStorage.setItem('pos_admin_sider', collapsed ? '0' : '1')
    setCollapsed(!collapsed)
  }

  const navigation = (compact: boolean, color: 'dark' | 'light') => (
    <Menu
      theme={color}
      mode="inline"
      items={items}
      selectedKeys={[selected]}
      openKeys={compact ? undefined : openKeys}
      onOpenChange={(keys) => setOpenKeys(keys)}
      onClick={({ key }) => {
        setNavigationOpen(false)
        navigate(key)
      }}
    />
  )

  return (
    <Layout style={{ minHeight: '100vh' }}>
      <Sider
        className="admin-desktop-nav"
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
        {navigation(collapsed, 'dark')}
      </Sider>
      <Drawer
        placement="left"
        width={280}
        title="POS Admin"
        open={narrow && navigationOpen}
        onClose={() => setNavigationOpen(false)}
        styles={{ body: { padding: 0 } }}
      >
        {navigation(false, 'light')}
      </Drawer>
      <Layout style={{ minWidth: 0 }}>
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
          <Button
            type="text"
            aria-label="Menyu"
            aria-expanded={narrow ? navigationOpen : !collapsed}
            icon={narrow || collapsed ? <MenuUnfoldOutlined /> : <MenuFoldOutlined />}
            onClick={toggle}
          />
          <Space>
            {user?.shop && (
              <Tag color="blue" style={{ fontSize: 13, padding: '2px 8px' }}>
                {user.shop.name}
              </Tag>
            )}
            {can('sale.create') && (
              <Button type="primary" icon={<ShoppingCartOutlined />} onClick={() => navigate('/pos')}>
                Kassa (POS)
              </Button>
            )}
            <Avatar size="small" icon={<UserOutlined />} style={{ background: token.colorPrimary }} />
            <span className="admin-user-name">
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
        <Content className="admin-content">
          <Suspense fallback={<div style={{ textAlign: 'center', padding: 80 }}><Spin size="large" /></div>}>
            <Outlet />
          </Suspense>
        </Content>
      </Layout>
    </Layout>
  )
}
