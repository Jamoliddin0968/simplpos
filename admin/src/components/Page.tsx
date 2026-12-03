import { ArrowLeftOutlined } from '@ant-design/icons'
import { Button, Card, Result, Space, Typography } from 'antd'
import type { ReactNode } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuth, type Perm } from '../auth/AuthContext'

export function Page({
  title,
  extra,
  back,
  children,
  card = true,
}: {
  title: ReactNode
  extra?: ReactNode
  back?: boolean | string
  children: ReactNode
  card?: boolean
}) {
  const navigate = useNavigate()
  return (
    <div className="page">
      <div className="page-head">
        <Space align="center">
          {back && (
            <Button
              type="text"
              icon={<ArrowLeftOutlined />}
              onClick={() => (typeof back === 'string' ? navigate(back) : navigate(-1))}
            />
          )}
          <Typography.Title level={4} style={{ margin: 0 }}>
            {title}
          </Typography.Title>
        </Space>
        {extra && <Space wrap>{extra}</Space>}
      </div>
      {card ? <Card variant="borderless">{children}</Card> : children}
    </div>
  )
}

/** Filtrlar qatori. */
export function Toolbar({ children }: { children: ReactNode }) {
  return (
    <Space wrap style={{ marginBottom: 16 }}>
      {children}
    </Space>
  )
}

export function Forbidden() {
  return <Result status="403" title="Ruxsat yo'q" subTitle="Bu sahifani ko'rish uchun ruxsatingiz yo'q." />
}

/** Route darajasidagi ruxsat tekshiruvi. */
export function RequirePerm({ perm, children }: { perm: Perm; children: ReactNode }) {
  const { can } = useAuth()
  return can(perm) ? <>{children}</> : <Forbidden />
}
