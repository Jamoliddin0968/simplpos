import {
  AppstoreOutlined,
  BarChartOutlined,
  CarOutlined,
  DashboardOutlined,
  InboxOutlined,
  SettingOutlined,
  ShoppingCartOutlined,
  TeamOutlined,
  WalletOutlined,
} from '@ant-design/icons'
import { lazy, type ComponentType, type LazyExoticComponent, type ReactNode } from 'react'
import type { Perm } from './auth/AuthContext'

type Lazy = LazyExoticComponent<ComponentType>
const L = (f: () => Promise<{ default: ComponentType }>): Lazy => lazy(f)

export interface RouteDef {
  path: string
  element: Lazy
  perm?: Perm
}

export interface MenuLeaf {
  path: string
  label: string
  perm?: Perm
}
export interface MenuGroup {
  key: string
  label: string
  icon: ReactNode
  path?: string
  perm?: Perm
  children?: MenuLeaf[]
}

export const MENU: MenuGroup[] = [
  { key: 'home', label: 'Bosh sahifa', icon: <DashboardOutlined />, path: '/' },
  {
    key: 'catalog',
    label: 'Katalog',
    icon: <AppstoreOutlined />,
    children: [
      { path: '/catalog/products', label: 'Tovarlar', perm: 'product.view' },
      { path: '/catalog/categories', label: 'Kategoriyalar', perm: 'product.view' },
      { path: '/catalog/units', label: "O'lchov birliklari", perm: 'product.view' },
      { path: '/catalog/price-types', label: 'Narx turlari', perm: 'product.view' },
      { path: '/catalog/scale-formats', label: 'Tarozi formatlari', perm: 'product.view' },
    ],
  },
  {
    key: 'stock',
    label: 'Ombor',
    icon: <InboxOutlined />,
    children: [
      { path: '/stock/balances', label: 'Qoldiqlar', perm: 'product.view' },
      { path: '/stock/batches', label: 'Partiyalar', perm: 'report.stock' },
      { path: '/stock/movements', label: 'Ombor harakatlari', perm: 'report.stock' },
      { path: '/stock/inventories', label: 'Inventarizatsiya', perm: 'inventory.manage' },
      { path: '/stock/write-offs', label: 'Hisobdan chiqarish', perm: 'write_off.create' },
    ],
  },
  {
    key: 'supply',
    label: "Ta'minot",
    icon: <CarOutlined />,
    children: [
      { path: '/supply/suppliers', label: "Ta'minotchilar", perm: 'purchase.create' },
      { path: '/supply/purchases', label: 'Kirimlar', perm: 'purchase.create' },
      { path: '/supply/payments', label: "Ta'minotchiga to'lovlar", perm: 'supplier.payment' },
      { path: '/supply/returns', label: "Ta'minotchiga qaytarish", perm: 'supplier.return' },
    ],
  },
  {
    key: 'customers',
    label: 'Mijozlar',
    icon: <TeamOutlined />,
    children: [
      { path: '/customers/list', label: 'Mijozlar', perm: 'sale.create' },
      { path: '/customers/payments', label: "Mijoz to'lovlari", perm: 'customer.payment' },
    ],
  },
  {
    key: 'sales',
    label: 'Sotuv',
    icon: <ShoppingCartOutlined />,
    children: [
      { path: '/sales/list', label: 'Sotuvlar', perm: 'sale.create' },
      { path: '/sales/returns', label: 'Qaytarishlar', perm: 'sale.return' },
      { path: '/sales/promotions', label: 'Aksiyalar', perm: 'product.view' },
    ],
  },
  {
    key: 'cash',
    label: 'Kassa',
    icon: <WalletOutlined />,
    children: [
      { path: '/cash/shifts', label: 'Smenalar', perm: 'report.cashier' },
      { path: '/cash/expenses', label: 'Xarajatlar', perm: 'expense.manage' },
      { path: '/cash/expense-categories', label: 'Xarajat turlari', perm: 'expense.create' },
      { path: '/cash/operations', label: 'Kassa amaliyotlari', perm: 'cash.operation' },
      { path: '/cash/registers', label: 'Kassalar', perm: 'shift.open' },
      { path: '/cash/payment-methods', label: "To'lov usullari" },
    ],
  },
  {
    key: 'reports',
    label: 'Hisobotlar',
    icon: <BarChartOutlined />,
    children: [
      { path: '/reports/profit', label: 'Foyda', perm: 'report.profit' },
      { path: '/reports/cashiers', label: 'Kassirlar', perm: 'report.cashier' },
      { path: '/reports/abc', label: 'ABC tahlil', perm: 'report.sales' },
      { path: '/reports/stock', label: 'Ombor', perm: 'report.stock' },
    ],
  },
  {
    key: 'system',
    label: 'Tizim',
    icon: <SettingOutlined />,
    children: [
      { path: '/system/users', label: 'Foydalanuvchilar', perm: 'user.manage' },
      { path: '/system/roles', label: 'Rollar', perm: 'user.manage' },
      { path: '/system/settings', label: "Do'kon sozlamalari" },
      { path: '/system/audit', label: 'Audit jurnali', perm: 'audit.view' },
    ],
  },
]

export const ROUTES: RouteDef[] = [
  { path: '/', element: L(() => import('./pages/Dashboard')) },
  // katalog
  { path: '/catalog/products', element: L(() => import('./pages/catalog/Products')), perm: 'product.view' },
  { path: '/catalog/products/new', element: L(() => import('./pages/catalog/ProductEdit')), perm: 'product.manage' },
  { path: '/catalog/products/:id', element: L(() => import('./pages/catalog/ProductEdit')), perm: 'product.view' },
  { path: '/catalog/categories', element: L(() => import('./pages/catalog/Categories')), perm: 'product.view' },
  { path: '/catalog/units', element: L(() => import('./pages/catalog/Units')), perm: 'product.view' },
  { path: '/catalog/price-types', element: L(() => import('./pages/catalog/PriceTypes')), perm: 'product.view' },
  { path: '/catalog/scale-formats', element: L(() => import('./pages/catalog/ScaleFormats')), perm: 'product.view' },
  // ombor
  { path: '/stock/balances', element: L(() => import('./pages/stock/Balances')), perm: 'product.view' },
  { path: '/stock/batches', element: L(() => import('./pages/stock/Batches')), perm: 'report.stock' },
  { path: '/stock/movements', element: L(() => import('./pages/stock/Movements')), perm: 'report.stock' },
  { path: '/stock/inventories', element: L(() => import('./pages/stock/Inventories')), perm: 'inventory.manage' },
  { path: '/stock/inventories/:id', element: L(() => import('./pages/stock/InventoryDetail')), perm: 'inventory.manage' },
  { path: '/stock/write-offs', element: L(() => import('./pages/stock/WriteOffs')), perm: 'write_off.create' },
  // ta'minot
  { path: '/supply/suppliers', element: L(() => import('./pages/supply/Suppliers')), perm: 'purchase.create' },
  { path: '/supply/purchases', element: L(() => import('./pages/supply/Purchases')), perm: 'purchase.create' },
  { path: '/supply/purchases/new', element: L(() => import('./pages/supply/PurchaseEdit')), perm: 'purchase.create' },
  { path: '/supply/purchases/:id', element: L(() => import('./pages/supply/PurchaseEdit')), perm: 'purchase.create' },
  { path: '/supply/payments', element: L(() => import('./pages/supply/SupplierPayments')), perm: 'supplier.payment' },
  { path: '/supply/returns', element: L(() => import('./pages/supply/SupplierReturns')), perm: 'supplier.return' },
  // mijozlar
  { path: '/customers/list', element: L(() => import('./pages/customers/Customers')), perm: 'sale.create' },
  { path: '/customers/list/:id', element: L(() => import('./pages/customers/CustomerDetail')), perm: 'sale.create' },
  { path: '/customers/payments', element: L(() => import('./pages/customers/CustomerPayments')), perm: 'customer.payment' },
  // sotuv
  { path: '/sales/list', element: L(() => import('./pages/sales/Sales')), perm: 'sale.create' },
  { path: '/sales/list/:id', element: L(() => import('./pages/sales/SaleDetail')), perm: 'sale.create' },
  { path: '/sales/returns', element: L(() => import('./pages/sales/SaleReturns')), perm: 'sale.return' },
  { path: '/sales/promotions', element: L(() => import('./pages/sales/Promotions')), perm: 'product.view' },
  // kassa
  { path: '/cash/shifts', element: L(() => import('./pages/cash/Shifts')), perm: 'report.cashier' },
  { path: '/cash/expenses', element: L(() => import('./pages/cash/Expenses')), perm: 'expense.manage' },
  { path: '/cash/expense-categories', element: L(() => import('./pages/cash/ExpenseCategories')), perm: 'expense.create' },
  { path: '/cash/operations', element: L(() => import('./pages/cash/CashOperations')), perm: 'cash.operation' },
  { path: '/cash/registers', element: L(() => import('./pages/cash/CashRegisters')), perm: 'shift.open' },
  { path: '/cash/payment-methods', element: L(() => import('./pages/cash/PaymentMethods')) },
  // hisobotlar
  { path: '/reports/profit', element: L(() => import('./pages/reports/Profit')), perm: 'report.profit' },
  { path: '/reports/cashiers', element: L(() => import('./pages/reports/Cashiers')), perm: 'report.cashier' },
  { path: '/reports/abc', element: L(() => import('./pages/reports/Abc')), perm: 'report.sales' },
  { path: '/reports/stock', element: L(() => import('./pages/reports/StockReport')), perm: 'report.stock' },
  // tizim
  { path: '/system/users', element: L(() => import('./pages/system/Users')), perm: 'user.manage' },
  { path: '/system/roles', element: L(() => import('./pages/system/Roles')), perm: 'user.manage' },
  { path: '/system/settings', element: L(() => import('./pages/system/Settings')) },
  { path: '/system/audit', element: L(() => import('./pages/system/AuditLogs')), perm: 'audit.view' },
]
