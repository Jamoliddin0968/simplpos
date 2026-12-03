import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { App as AntApp, ConfigProvider } from 'antd'
import enUS from 'antd/locale/en_US'
import dayjs from 'dayjs'
import 'dayjs/locale/uz-latn'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import App from './App'
import { AuthProvider } from './auth/AuthContext'
import { FeedbackBridge } from './lib/feedback'
import './styles.css'

dayjs.locale('uz-latn')

const queryClient = new QueryClient({
  defaultOptions: {
    queries: { retry: 1, refetchOnWindowFocus: false, staleTime: 5_000 },
  },
})

// antd'da o'zbek lokali yo'q — inglizcha asosda asosiy matnlarni o'zbekchalashtiramiz
const locale = {
  ...enUS,
  locale: 'uz',
  Pagination: { ...enUS.Pagination, items_per_page: '/ sahifa', jump_to: "O'tish", page: 'sahifa' },
  Table: {
    ...enUS.Table,
    filterConfirm: 'OK',
    filterReset: 'Tozalash',
    emptyText: "Ma'lumot yo'q",
    triggerDesc: 'Kamayish tartibida',
    triggerAsc: "O'sish tartibida",
    cancelSort: 'Tartibni bekor qilish',
  },
  Empty: { description: "Ma'lumot yo'q" },
  Modal: { okText: 'OK', cancelText: 'Bekor', justOkText: 'OK' },
  Popconfirm: { okText: 'Ha', cancelText: "Yo'q" },
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <ConfigProvider
      locale={locale}
      theme={{
        token: { colorPrimary: '#1677ff', borderRadius: 6, fontSize: 14 },
        components: { Layout: { bodyBg: '#f3f5f8' } },
      }}
    >
      <AntApp>
        <FeedbackBridge />
        <QueryClientProvider client={queryClient}>
          <BrowserRouter>
            <AuthProvider>
              <App />
            </AuthProvider>
          </BrowserRouter>
        </QueryClientProvider>
      </AntApp>
    </ConfigProvider>
  </StrictMode>,
)
