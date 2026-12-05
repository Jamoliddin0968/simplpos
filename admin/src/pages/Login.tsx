import { LockOutlined, ShopOutlined, UserOutlined } from '@ant-design/icons'
import { Alert, Button, Card, Form, Input, Typography } from 'antd'
import { isAxiosError } from 'axios'
import { useState } from 'react'
import { Navigate, useLocation, useNavigate } from 'react-router-dom'
import { useAuth } from '../auth/AuthContext'
import { errorText } from '../lib/feedback'

export default function Login() {
  const { user, login } = useAuth()
  const navigate = useNavigate()
  const location = useLocation()
  const [error, setError] = useState<string | null>(null)
  const [loading, setLoading] = useState(false)
  const from = (location.state as { from?: string } | null)?.from || '/'

  if (user) return <Navigate to={from} replace />

  const onFinish = async (v: { username: string; password: string }) => {
    setLoading(true)
    setError(null)
    try {
      await login(v.username, v.password)
      navigate(from, { replace: true })
    } catch (e) {
      const status = isAxiosError(e) ? e.response?.status : undefined
      // 403 — do'kon bloklangan, 429 — urinishlar ko'p (backend xabarini ko'rsatamiz)
      setError(status === 401 ? "Login yoki parol noto'g'ri." : errorText(e))
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="login-wrap">
      <Card style={{ width: 380 }}>
        <div style={{ textAlign: 'center', marginBottom: 24 }}>
          <ShopOutlined style={{ fontSize: 40, color: '#1677ff' }} />
          <Typography.Title level={3} style={{ marginTop: 8, marginBottom: 0 }}>
            SimplPOS
          </Typography.Title>
          <Typography.Text type="secondary">Do'kon tizimiga kirish</Typography.Text>
        </div>
        {error && <Alert type="error" message={error} showIcon style={{ marginBottom: 16 }} />}
        <Form layout="vertical" onFinish={onFinish} autoComplete="on">
          <Form.Item name="username" label="Login" rules={[{ required: true, message: 'Loginni kiriting' }]}>
            <Input prefix={<UserOutlined />} size="large" autoFocus autoCapitalize="off" />
          </Form.Item>
          <Form.Item name="password" label="Parol" rules={[{ required: true, message: 'Parolni kiriting' }]}>
            <Input.Password prefix={<LockOutlined />} size="large" />
          </Form.Item>
          <Button type="primary" htmlType="submit" block size="large" loading={loading}>
            Kirish
          </Button>
        </Form>
      </Card>
    </div>
  )
}
