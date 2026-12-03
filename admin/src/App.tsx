import { Result, Spin } from 'antd'
import { lazy, Suspense, type ReactNode } from 'react'
import { Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { useAuth } from './auth/AuthContext'
import { RequirePerm } from './components/Page'
import { AppLayout } from './layout/AppLayout'
import Login from './pages/Login'
import { ROUTES } from './routes'

const Pos = lazy(() => import('./pages/pos/Pos'))

function useGate() {
  const { user, loading } = useAuth()
  const location = useLocation()
  if (loading)
    return (
      <div style={{ textAlign: 'center', paddingTop: 160 }}>
        <Spin size="large" />
      </div>
    )
  if (!user) return <Navigate to="/login" replace state={{ from: location.pathname + location.search }} />
  return null
}

/** Kassa ekrani — admin panel menyusisiz, to'liq ekran. */
function PosGate() {
  const gate = useGate()
  if (gate) return gate
  return (
    <RequirePerm perm="sale.create">
      <Suspense fallback={<Spin />}>
        <Pos />
      </Suspense>
    </RequirePerm>
  )
}

/** Bosh sahifa: faqat kassir bo'lsa — kassa ekraniga. */
function Home({ active, children }: { active: boolean; children: ReactNode }) {
  const { cashierOnly } = useAuth()
  return active && cashierOnly ? <Navigate to="/pos" replace /> : <>{children}</>
}

function Protected() {
  const { user, loading } = useAuth()
  const location = useLocation()
  if (loading)
    return (
      <div style={{ textAlign: 'center', paddingTop: 160 }}>
        <Spin size="large" />
      </div>
    )
  if (!user) return <Navigate to="/login" replace state={{ from: location.pathname + location.search }} />
  return <AppLayout />
}

export default function App() {
  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route path="/pos" element={<PosGate />} />
      <Route element={<Protected />}>
        {ROUTES.map(({ path, element: El, perm }) => (
          <Route
            key={path}
            path={path}
            element={
              <Home active={path === '/'}>
                <RequirePerm perm={perm}>
                  <Suspense fallback={<Spin />}>
                    <El />
                  </Suspense>
                </RequirePerm>
              </Home>
            }
          />
        ))}
        <Route path="*" element={<Result status="404" title="Sahifa topilmadi" />} />
      </Route>
    </Routes>
  )
}
