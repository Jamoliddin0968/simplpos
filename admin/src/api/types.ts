/** Backend serializerlariga mos turlar. Decimal maydonlar satr ("12000.00") bo'lib keladi. */
export type Dec = string
export type ID = number

export interface Me {
  id: ID
  username: string
  full_name: string
  phone: string
  role: ID | null
  role_name: string | null
  is_superuser: boolean
  permissions: string[]
  max_discount_percent: Dec
  /** Foydalanuvchi ishlayotgan do'kon */
  shop?: { code: string; name: string } | null
}

export interface Category {
  id: ID
  name: string
  parent: ID | null
  parent_name: string | null
  is_active: boolean
}
export interface Unit {
  id: ID
  name: string
  short_name: string
  allow_fraction: boolean
}
export interface PriceType {
  id: ID
  name: string
  is_default: boolean
}
export interface ScaleFormat {
  id: ID
  prefix: string
  plu_length: number
  value_type: 'weight' | 'price'
  value_length: number
  divisor: number
  is_active: boolean
}

export interface ProductPrice {
  id?: ID
  price_type: ID
  price_type_name?: string
  min_quantity: Dec
  price: Dec
}
export interface ProductPackage {
  id?: ID
  name: string
  ratio: Dec
  is_base: boolean
  ikpu_package_code: string
  is_active: boolean
  barcodes: string[]
  prices: ProductPrice[]
}
export interface ProductListItem {
  id: ID
  name: string
  sku: string | null
  barcode: string | null
  category: ID | null
  category_name: string | null
  unit: ID
  unit_name: string
  is_weighted: boolean
  plu_code: string | null
  track_expiry: boolean
  requires_marking: boolean
  stock_quantity: Dec
  min_stock: Dec
  is_low: boolean
  last_cost_price?: Dec
  retail_price: Dec | null
  vat_percent: Dec
  is_active: boolean
}
export interface Product extends ProductListItem {
  ikpu_code: string
  description: string
  packages: ProductPackage[]
  created_at: string
  updated_at: string
}
export interface PriceHistory {
  id: ID
  created_at: string
  package_name: string
  price_type_name: string
  min_quantity: Dec
  old_price: Dec | null
  new_price: Dec | null
  source: 'manual' | 'purchase'
  changed_by_name: string
  reason: string
}

export interface Batch {
  id: ID
  product: ID
  product_name: string
  source: string
  batch_number: string
  expiry_date: string | null
  days_left: number | null
  cost_price: Dec
  initial_quantity: Dec
  remaining_quantity: Dec
  received_at: string
}
export interface StockMovement {
  id: ID
  created_at: string
  product: ID
  product_name: string
  batch: ID | null
  type: string
  type_display: string
  status: 'done' | 'cancelled'
  status_display: string
  quantity: Dec
  balance_after: Dec
  cost_price: Dec
  document_type: string
  document_id: ID | null
  user_name: string
}
export interface Inventory {
  id: ID
  number: string
  status: 'draft' | 'counting' | 'completed' | 'cancelled'
  category: ID | null
  category_name: string | null
  responsible_user: ID
  responsible_user_name: string
  started_at: string | null
  completed_at: string | null
  shortage_amount: Dec
  surplus_amount: Dec
  note: string
  items_count: number
  created_at: string
}
export interface InventoryItem {
  id: ID
  product: ID
  product_name: string
  batch: ID | null
  batch_expiry: string | null
  expected_quantity: Dec
  actual_quantity: Dec | null
  difference: Dec | null
  cost_price: Dec
  difference_amount: Dec | null
}
export interface WriteOffItem {
  id?: ID
  product: ID
  product_name?: string
  batch: ID
  batch_expiry?: string | null
  quantity: Dec
  cost_price?: Dec
  total?: Dec
}
export interface WriteOff {
  id: ID
  number: string
  reason: string
  status: 'draft' | 'approved' | 'cancelled'
  total_amount: Dec
  created_by_name: string
  approved_by_name: string | null
  approved_at: string | null
  note: string
  items: WriteOffItem[]
  created_at: string
}

export interface Supplier {
  id: ID
  name: string
  contact_person: string
  phone: string
  inn: string
  address: string
  debt_balance: Dec
  is_active: boolean
  note: string
  created_at: string
}
export interface PurchaseItem {
  id?: ID
  product: ID
  product_name?: string
  package: ID
  package_name?: string
  track_expiry?: boolean
  quantity: Dec
  base_quantity?: Dec
  cost_price: Dec
  total?: Dec
  batch_number: string
  expiry_date: string | null
  new_retail_price: Dec | null
}
export interface Purchase {
  id: ID
  number: string
  supplier: ID
  supplier_name: string
  invoice_number: string
  invoice_date: string | null
  status: 'draft' | 'received' | 'cancelled'
  total_amount: Dec
  paid_amount: Dec
  received_by_name: string | null
  received_at: string | null
  created_by_name: string
  note: string
  items: PurchaseItem[]
  created_at: string
}
export interface SupplierPayment {
  id: ID
  number: string
  created_at: string
  supplier: ID
  supplier_name: string
  purchase: ID | null
  purchase_number: string | null
  payment_method_name: string
  shift: ID | null
  amount: Dec
  paid_by_name: string
  status: 'active' | 'cancelled'
  note: string
}
export interface SupplierReturnItem {
  id?: ID
  product: ID
  product_name?: string
  batch: ID
  batch_expiry?: string | null
  base_quantity: Dec
  cost_price?: Dec
  total?: Dec
}
export interface SupplierReturn {
  id: ID
  number: string
  supplier: ID
  supplier_name: string
  purchase: ID | null
  status: 'draft' | 'completed' | 'cancelled'
  total_amount: Dec
  reason: string
  completed_at: string | null
  items: SupplierReturnItem[]
  created_at: string
}
export interface StatementRow {
  id: ID
  created_at: string
  type: string
  amount: number
  balance_after: number
  document_type: string
  document_id: ID | null
  note: string
}
export interface Statement {
  opening_balance: number
  debit: number
  credit: number
  closing_balance: number
  rows: StatementRow[]
}

export interface Customer {
  id: ID
  full_name: string
  phone: string
  extra_phone: string
  address: string
  price_type: ID | null
  price_type_name: string | null
  debt_balance: Dec
  debt_limit: Dec | null
  default_debt_days: number | null
  telegram_chat_id: string
  sms_enabled: boolean
  is_active: boolean
  note: string
  overdue_amount: Dec | null
  nearest_due_date: string | null
  created_at: string
}
export interface CustomerPayment {
  id: ID
  number: string
  created_at: string
  customer: ID
  customer_name: string
  payment_method_name: string
  shift: ID | null
  amount: Dec
  received_by_name: string
  status: 'active' | 'cancelled'
  note: string
  /** sale_id null — boshlang'ich qoldiq yoki tuzatish qarziga taqsimlangan */
  allocations: { sale_id: ID | null; sale_number: string; amount: Dec }[]
}

export interface SaleListItem {
  id: ID
  number: string
  created_at: string
  shift: ID
  cash_register_name: string
  cashier: ID
  cashier_name: string
  customer: ID | null
  customer_name: string | null
  status: 'completed' | 'partially_returned' | 'returned' | 'cancelled'
  subtotal: Dec
  items_discount: Dec
  receipt_discount: Dec
  total_amount: Dec
  vat_amount: Dec
  paid_amount: Dec
  debt_amount: Dec
  debt_paid_amount: Dec
  debt_remaining: Dec
  debt_due_date: string | null
}
export interface SaleItem {
  id: ID
  product: ID
  product_name: string
  package_name: string
  quantity: Dec
  ratio: Dec
  base_quantity: Dec
  unit_price: Dec
  discount_amount: Dec
  promotion_name: string | null
  total: Dec
  net_total: Dec
  cost_amount: Dec
  returned_quantity: Dec
  ikpu_code: string
  vat_percent: Dec
  vat_amount: Dec
  markings: string[]
}
export interface Sale extends SaleListItem {
  price_type_name: string
  receipt_promotion_name: string | null
  discount_approved_by_name: string | null
  cancelled_by_name: string | null
  cancelled_at: string | null
  cancel_reason: string
  note: string
  items: SaleItem[]
  payments: {
    id: ID
    payment_method: ID
    payment_method_name: string
    amount: Dec
    received_amount: Dec | null
    change_amount: Dec
    transaction_ref: string
  }[]
  returns: { id: ID; number: string; total_amount: Dec; created_at: string }[]
}
export interface SaleReturn {
  id: ID
  number: string
  created_at: string
  sale: ID
  sale_number: string
  shift: ID
  user_name: string
  total_amount: Dec
  debt_reduction_amount: Dec
  refund_amount: Dec
  refund_method_name: string | null
  vat_amount: Dec
  reason: string
  items: { id: ID; product_name: string; quantity: Dec; amount: Dec }[]
}
export interface PromotionItem {
  id?: ID
  product: ID | null
  product_name?: string | null
  category: ID | null
  category_name?: string | null
  quantity: Dec | null
}
export interface Promotion {
  id: ID
  name: string
  type: 'percent' | 'fixed_amount' | 'buy_x_get_y' | 'receipt_threshold' | 'bundle'
  type_display: string
  value: Dec
  buy_quantity: Dec | null
  free_quantity: Dec | null
  min_receipt_amount: Dec | null
  starts_at: string
  ends_at: string | null
  priority: number
  is_active: boolean
  items: PromotionItem[]
}

export interface CashRegister {
  id: ID
  name: string
  fiscal_module_serial: string
  fiscal_terminal_id: string
  last_z_number: number
  is_active: boolean
  open_shift: ID | null
}
export interface PaymentMethod {
  id: ID
  name: string
  type: 'cash' | 'card' | 'online'
  requires_reference: boolean
  is_active: boolean
}
export interface Shift {
  id: ID
  cash_register: ID
  cash_register_name: string
  z_number: number | null
  status: 'open' | 'closed'
  opened_by_name: string
  opened_at: string
  opening_cash: Dec
  closed_by_name: string | null
  closed_at: string | null
  note: string
  active_cashier: { id: ID; name: string } | null
}
export interface ShiftReport {
  shift_id: ID
  cash_register: string
  z_number: number | null
  status: 'open' | 'closed'
  opened_at: string
  closed_at: string | null
  opening_cash: number | string
  sales_count: number
  cancelled_count: number
  subtotal: number
  discount: number
  total: number
  vat: number
  debt_given: number
  returns_count: number
  returns_total: number
  customer_payments: number
  expenses: number
  cash_in: number
  cash_out: number
  by_method: {
    payment_method_id: ID
    payment_method: string
    expected: number | string
    actual: number | string | null
    difference: number | string | null
  }[]
  cashiers: { cashier: string; started_at: string; ended_at: string | null; handover_cash: number | string | null }[]
}
export interface ExpenseCategory {
  id: ID
  name: string
  parent: ID | null
  is_active: boolean
}
export interface Expense {
  id: ID
  category: ID
  category_name: string
  amount: Dec
  payment_method: ID
  payment_method_name: string
  shift: ID | null
  expense_date: string
  description: string
  created_by_name: string
  status: 'active' | 'cancelled'
  created_at: string
}
export interface CashOperation {
  id: ID
  shift: ID
  type: 'in' | 'out'
  amount: Dec
  reason: string
  user_name: string
  created_at: string
}

export interface User {
  id: ID
  username: string
  full_name: string
  phone: string
  role: ID | null
  role_name: string | null
  is_active: boolean
  is_superuser: boolean
  last_login: string | null
  has_pin: boolean
}
export interface Role {
  id: ID
  name: string
  max_discount_percent: Dec
  is_system: boolean
  permissions: string[]
  users_count: number
}
export interface Permission {
  id: ID
  code: string
  name: string
  group: string
}
export interface AuditLog {
  id: ID
  created_at: string
  user: ID | null
  user_name: string | null
  action: string
  entity_type: string
  entity_id: string | null
  old_values: unknown
  new_values: unknown
  ip_address: string | null
}
export interface StoreSettings {
  name: string
  legal_name: string
  inn: string
  is_vat_payer: boolean
  address: string
  phone: string
  receipt_header: string
  receipt_footer: string
  expiry_warning_days: number
  debt_reminder_days_before: number
  overdue_reminder_interval_days: number
  default_debt_days: number
}
