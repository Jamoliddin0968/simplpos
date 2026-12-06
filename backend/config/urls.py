from django.contrib import admin
from django.urls import include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView
from rest_framework.routers import DefaultRouter

from apps.cashbox import api as cashbox
from apps.catalog import api as catalog
from apps.core import api as core
from apps.core import marketing, windows_updates
from apps.customers import api as customers
from apps.inventory import api as inventory
from apps.promotions import api as promotions
from apps.sales import api as sales
from apps.sales.offline import OfflineView
from apps.suppliers import api as suppliers
from apps.users import api as users

router = DefaultRouter()
# tizim
router.register("users", users.UserViewSet, basename="user")
router.register("roles", users.RoleViewSet)
router.register("permissions", users.PermissionViewSet)
router.register("audit-logs", core.AuditLogViewSet)
# katalog
router.register("categories", catalog.CategoryViewSet)
router.register("units", catalog.UnitViewSet)
router.register("price-types", catalog.PriceTypeViewSet)
router.register("scale-formats", catalog.ScaleBarcodeFormatViewSet)
router.register("products", catalog.ProductViewSet, basename="product")
# ombor
router.register("batches", inventory.BatchViewSet)
router.register("stock-movements", inventory.StockMovementViewSet)
router.register("inventories", inventory.InventoryViewSet)
router.register("write-offs", inventory.WriteOffViewSet)
# kassa
router.register("cash-registers", cashbox.CashRegisterViewSet)
router.register("payment-methods", cashbox.PaymentMethodViewSet)
router.register("shifts", cashbox.ShiftViewSet)
router.register("cash-operations", cashbox.CashOperationViewSet)
router.register("expense-categories", cashbox.ExpenseCategoryViewSet)
router.register("expenses", cashbox.ExpenseViewSet)
# sotuv
router.register("promotions", promotions.PromotionViewSet)
router.register("sales", sales.SaleViewSet, basename="sale")
router.register("sale-returns", sales.SaleReturnViewSet)
router.register("fiscal-receipts", sales.FiscalReceiptViewSet)
# mijoz
router.register("customers", customers.CustomerViewSet, basename="customer")
router.register("customer-payments", customers.CustomerPaymentViewSet)
router.register("notifications", customers.NotificationLogViewSet)
# ta'minot
router.register("suppliers", suppliers.SupplierViewSet)
router.register("purchases", suppliers.PurchaseViewSet)
router.register("supplier-payments", suppliers.SupplierPaymentViewSet)
router.register("supplier-returns", suppliers.SupplierReturnViewSet)

api_v1 = [
    path("offline/start/", OfflineView.as_view(), {"action": "start"}),
    path("offline/sale/", OfflineView.as_view(), {"action": "sale"}),
    path("offline/release/", OfflineView.as_view(), {"action": "release"}),
    path("demo-requests/", marketing.DemoRequestView.as_view(), name="demo-requests"),
    path("updates/windows-x64.json", windows_updates.windows_update_manifest),
    path("updates/<str:filename>", windows_updates.windows_update_installer),
    path("auth/login/", users.LoginView.as_view()),
    path("auth/refresh/", users.RefreshView.as_view()),
    path("auth/me/", users.MeView.as_view()),
    path("auth/change-password/", users.ChangePasswordView.as_view()),
    path("settings/", core.StoreView.as_view()),
    path("reports/dashboard/", core.DashboardView.as_view()),
    path("reports/profit/", core.ProfitReportView.as_view()),
    path("reports/cashiers/", core.CashierReportView.as_view()),
    path("reports/abc/", core.AbcReportView.as_view()),
    path("reports/stock/", core.StockReportView.as_view()),
    path("reports/stock-balances/", core.StockBalanceView.as_view()),
    path("", include(router.urls)),
]

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/v1/", include(api_v1)),
    path("api/schema/", SpectacularAPIView.as_view(), name="schema"),
    path("api/docs/", SpectacularSwaggerView.as_view(url_name="schema")),
]
