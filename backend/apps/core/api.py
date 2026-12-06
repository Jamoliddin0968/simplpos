"""Do'kon sozlamalari, audit jurnali, dashboard va hisobotlar."""

from datetime import timedelta
from decimal import ROUND_HALF_UP, Decimal

from django.db.models import Count, DecimalField, ExpressionWrapper, F, Max, Q, Sum
from django.db.models.functions import Coalesce, TruncDate
from django.utils import timezone
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import mixins, serializers, viewsets
from rest_framework.exceptions import PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.utils import CENT, MILLI, D, audit, r2

from .models import AuditLog, Store
from apps.sales.models import SALE_ACTIVE_STATUSES

ZERO_DEC = Decimal("0")


class StoreSerializer(serializers.ModelSerializer):
    class Meta:
        model = Store
        exclude = ["id", "created_at", "updated_at"]


class StoreView(APIView):
    serializer_class = StoreSerializer

    def get_permissions(self):
        return [IsAuthenticated()]

    def get(self, request):
        return Response(StoreSerializer(Store.load()).data)

    def put(self, request):
        if not request.user.has_code("settings.manage"):
            raise PermissionDenied("Sozlamalarni o'zgartirishga ruxsatingiz yo'q.")
        store = Store.load()
        before = StoreSerializer(store).data
        s = StoreSerializer(store, data=request.data, partial=True)
        s.is_valid(raise_exception=True)
        s.save()
        after = s.data
        # Jurnalga faqat haqiqatan o'zgargan maydonlar yoziladi
        changed = [k for k in s.validated_data if before.get(k) != after.get(k)]
        if changed:
            audit(request.user, "update", store, request=request,
                  old={k: before.get(k) for k in changed}, new={k: after.get(k) for k in changed})
        return Response(after)

    patch = put


class AuditLogSerializer(serializers.ModelSerializer):
    user_name = serializers.CharField(source="user.__str__", read_only=True, default=None)

    class Meta:
        model = AuditLog
        fields = ["id", "created_at", "user", "user_name", "action", "entity_type", "entity_id", "old_values", "new_values", "ip_address"]


class AuditLogViewSet(mixins.ListModelMixin, viewsets.GenericViewSet):
    queryset = AuditLog.objects.select_related("user")
    serializer_class = AuditLogSerializer
    filterset_fields = {"user": ["exact"], "action": ["exact"], "entity_type": ["exact"], "entity_id": ["exact"],
                        "created_at": ["date__gte", "date__lte"]}
    required_perms = {"*": "audit.view"}


# ---------------- Hisobotlar ----------------


MAX_REPORT_DAYS = 366  # bitta hisobot davri (og'ir so'rovlardan himoya)


class ReportPeriodSerializer(serializers.Serializer):
    date_from = serializers.DateField(required=False)
    date_to = serializers.DateField(required=False)


class ProfitReportParamsSerializer(ReportPeriodSerializer):
    group_by = serializers.ChoiceField(choices=("product", "category", "day"), required=False, default="product")


class AbcReportParamsSerializer(ReportPeriodSerializer):
    dead_days = serializers.IntegerField(required=False, default=30, min_value=1, max_value=3650)


class StockBalanceParamsSerializer(serializers.Serializer):
    category = serializers.IntegerField(required=False, min_value=1)


class PeriodReportSerializer(serializers.Serializer):
    date_from = serializers.DateField()
    date_to = serializers.DateField()
    rows = serializers.ListField(child=serializers.DictField())


class ProfitReportSerializer(PeriodReportSerializer):
    summary = serializers.DictField(child=serializers.DecimalField(max_digits=20, decimal_places=2))
    expenses_by_category = serializers.ListField(child=serializers.DictField())


class AbcReportSerializer(PeriodReportSerializer):
    dead_stock = serializers.ListField(child=serializers.DictField())


def _query_params(request, serializer_class):
    """So'rov parametrlarini serializer orqali tekshiradi (noto'g'ri qiymat -> 400, 500 emas)."""
    fields = serializer_class().fields
    data = {key: request.query_params[key] for key in fields if request.query_params.get(key)}
    params = serializer_class(data=data)
    params.is_valid(raise_exception=True)
    return params.validated_data


def _period(request, default_days=30, serializer_class=ReportPeriodSerializer):
    """(date_from, date_to, boshqa parametrlar). Davr MAX_REPORT_DAYS kundan oshmaydi."""
    params = dict(_query_params(request, serializer_class))
    date_to = params.pop("date_to", None) or timezone.localdate()
    date_from = params.pop("date_from", None)
    if date_from is None:
        date_from = date_to - timedelta(days=min(default_days - 1, date_to.toordinal() - 1))
    if date_from > date_to:
        raise serializers.ValidationError({"date_to": "Tugash sanasi boshlanish sanasidan oldin bo'lmasligi kerak."})
    if (date_to - date_from).days + 1 > MAX_REPORT_DAYS:
        raise serializers.ValidationError(
            {"date_from": f"Hisobot davri {MAX_REPORT_DAYS} kundan oshmasligi kerak. Qisqaroq davr tanlang."}
        )
    return date_from, date_to, params


def _sale_items(date_from, date_to):
    from apps.sales.models import SaleItem

    return SaleItem.objects.annotate(
        sale_time=Coalesce("sale__offline_occurred_at", "sale__created_at"),
    ).filter(sale__status__in=SALE_ACTIVE_STATUSES, sale_time__date__range=(date_from, date_to))


def _return_items(date_from, date_to):
    from apps.sales.models import SaleReturnItem

    return SaleReturnItem.objects.filter(
        sale_return__created_at__date__gte=date_from, sale_return__created_at__date__lte=date_to
    )


def _profit_rows(date_from, date_to, key, label):
    """Davrdagi sotuvlar minus shu davrdagi qaytarishlar, `key` bo'yicha guruhlangan.

    Kalitlar birlashmasi olinadi: davrda sotuvi bo'lmagan, lekin qaytarilgan tovar/kategoriya ham
    (manfiy miqdor va tushum bilan) qatorga chiqadi — aks holda jami tushum va foyda oshib ketadi.
    """
    sold = {
        r[key]: r
        for r in _sale_items(date_from, date_to).values(key, label).annotate(
            qty=Sum("base_quantity"), revenue=Sum("net_total"), cost=Sum("cost_amount")
        )
    }
    returned = {
        r["k"]: r
        for r in _return_items(date_from, date_to)
        .annotate(k=F(f"sale_item__{key}"), n=F(f"sale_item__{label}"))
        .values("k", "n")
        .annotate(qty=Sum("base_quantity"), revenue=Sum("amount"), cost=Sum("cost_amount"))
    }
    rows = []
    for k in sold.keys() | returned.keys():
        r, ret = sold.get(k, {}), returned.get(k, {})
        revenue = D(r.get("revenue")) - D(ret.get("revenue"))
        cost = D(r.get("cost")) - D(ret.get("cost"))
        rows.append({
            "id": k,
            "name": r.get(label) or ret.get("n") or "—",
            "quantity": D(r.get("qty")) - D(ret.get("qty")),
            "revenue": r2(revenue),
            "cost": r2(cost),
            "profit": r2(revenue - cost),
            "margin_percent": r2((revenue - cost) * 100 / revenue) if revenue else ZERO_DEC,
        })
    rows.sort(key=lambda x: (x["profit"], str(x["id"])), reverse=True)
    return rows


def _profit_rows_by_day(date_from, date_to):
    """Kunlar bo'yicha: sotuv kuni — haqiqiy sotuv vaqti (oflayn sotuvda offline_occurred_at)."""
    sold = {
        r["d"]: r
        for r in _sale_items(date_from, date_to).annotate(d=TruncDate("sale_time")).values("d").annotate(
            revenue=Sum("net_total"), cost=Sum("cost_amount"))
    }
    returned = {
        r["d"]: r
        for r in _return_items(date_from, date_to).annotate(d=TruncDate("sale_return__created_at")).values("d").annotate(
            revenue=Sum("amount"), cost=Sum("cost_amount"))
    }
    rows = []
    for d in sorted(sold.keys() | returned.keys()):
        r, ret = sold.get(d, {}), returned.get(d, {})
        rev = D(r.get("revenue")) - D(ret.get("revenue"))
        cost = D(r.get("cost")) - D(ret.get("cost"))
        rows.append({"id": str(d), "name": str(d), "revenue": r2(rev), "cost": r2(cost), "profit": r2(rev - cost)})
    return rows


# Hisobot javobidagi miqdor kalitlari (3 xona); qolgan barcha Decimal — pul yoki foiz (2 xona)
REPORT_QTY_KEYS = frozenset({"quantity", "stock_quantity", "min_stock", "remaining_quantity", "on_hand"})


def report_decimals(value, key=None):
    """Decimal qiymatlarni serializerlardagi kabi satrga aylantiradi: miqdor 3 xona, pul/foiz 2 xona.

    DRF JSON enkoderi oddiy dict ichidagi Decimal'ni float qiladi (aniqlik yo'qolishi mumkin);
    serializerlar esa Decimal'ni satr qilib qaytaradi. Butun sonlar, sanalar va None o'zgarmaydi.
    """
    if isinstance(value, Decimal):
        return format(value.quantize(MILLI if key in REPORT_QTY_KEYS else CENT, rounding=ROUND_HALF_UP), "f")
    if isinstance(value, dict):
        return {k: report_decimals(v, k) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [report_decimals(v, key) for v in value]
    return value


class ReportView(APIView):
    perm: str  # har bir hisobot o'z ruxsat kodini beradi

    @property
    def required_perms(self):
        return {"*": self.perm}

    def finalize_response(self, request, response, *args, **kwargs):
        # Barcha hisobotlar pul/miqdorni serializerlar bilan bir xil formatda (satr) qaytaradi
        if 200 <= response.status_code < 300 and getattr(response, "data", None) is not None:
            response.data = report_decimals(response.data)
        return super().finalize_response(request, response, *args, **kwargs)


class DashboardView(ReportView):
    perm = "report.sales"

    @extend_schema(responses=inline_serializer("DashboardReport", fields={
        "today": serializers.DictField(),
        "month": serializers.DictField(),
        "today_gross_profit": serializers.DecimalField(max_digits=20, decimal_places=2, required=False),
        "debtors_total": serializers.DecimalField(max_digits=20, decimal_places=2),
        "debtors_count": serializers.IntegerField(),
        "overdue_count": serializers.IntegerField(),
        "low_stock_count": serializers.IntegerField(),
        "expiring_count": serializers.IntegerField(),
        "open_shifts": serializers.ListField(child=serializers.DictField()),
        "chart": serializers.ListField(child=serializers.DictField()),
    }))
    def get(self, request):
        from apps.cashbox.models import Shift
        from apps.catalog.models import Product
        from apps.customers.models import Customer
        from apps.inventory.models import Batch
        from apps.sales.models import Sale

        today = timezone.localdate()
        month_start = today.replace(day=1)
        sales = Sale.objects.filter(status__in=SALE_ACTIVE_STATUSES).annotate(
            sale_time=Coalesce("offline_occurred_at", "created_at"),
        )

        def agg(qs):
            a = qs.aggregate(total=Sum("total_amount"), count=Count("id"))
            return {"total": D(a["total"]), "count": a["count"] or 0}

        today_items = _sale_items(today, today).aggregate(rev=Sum("net_total"), cost=Sum("cost_amount"))
        start = today - timedelta(days=29)
        by_day = {
            r["d"]: r
            for r in sales.filter(sale_time__date__gte=start)
            .annotate(d=TruncDate("sale_time"))
            .values("d")
            .annotate(total=Sum("total_amount"), count=Count("id"))
        }
        chart = []
        for i in range(30):
            d = start + timedelta(days=i)
            row = by_day.get(d, {})
            chart.append({"date": d, "total": D(row.get("total")), "count": row.get("count", 0)})
        from apps.core.models import Store

        warn = today + timedelta(days=Store.load().expiry_warning_days)
        data = {
            "today": agg(sales.filter(sale_time__date=today)),
            "month": agg(sales.filter(sale_time__date__gte=month_start)),
            "today_gross_profit": r2(D(today_items["rev"]) - D(today_items["cost"])),
            "debtors_total": D(Customer.objects.filter(debt_balance__gt=0).aggregate(s=Sum("debt_balance"))["s"]),
            "debtors_count": Customer.objects.filter(debt_balance__gt=0).count(),
            "overdue_count": sales.filter(debt_amount__gt=F("debt_paid_amount"), debt_due_date__lt=today).count(),
            "low_stock_count": Product.objects.filter(is_active=True, min_stock__gt=0, stock__quantity__lt=F("min_stock")).count(),
            "expiring_count": Batch.objects.filter(stock__quantity__gt=0, expiry_date__lte=warn).count(),
            "open_shifts": list(Shift.objects.filter(status="open").values("id", "cash_register__name", "opened_at")),
            "chart": chart,
        }
        if not request.user.has_code("report.profit"):
            data.pop("today_gross_profit")
        return Response(data)


class ProfitReportView(ReportView):
    """?date_from&date_to&group_by=product|category|day"""

    perm = "report.profit"

    @extend_schema(parameters=[ProfitReportParamsSerializer], responses=ProfitReportSerializer)
    def get(self, request):
        from apps.cashbox.models import Expense
        from apps.inventory.models import Inventory, WriteOff

        date_from, date_to, params = _period(request, serializer_class=ProfitReportParamsSerializer)
        group_by = params["group_by"]
        if group_by == "category":
            rows = _profit_rows(date_from, date_to, "product__category_id", "product__category__name")
        elif group_by == "day":
            rows = _profit_rows_by_day(date_from, date_to)
        else:
            rows = _profit_rows(date_from, date_to, "product_id", "product__name")

        revenue = sum((r["revenue"] for r in rows), ZERO_DEC)
        cost = sum((r["cost"] for r in rows), ZERO_DEC)
        expenses = list(
            Expense.objects.filter(status="active", expense_date__gte=date_from, expense_date__lte=date_to)
            .values("category__name").annotate(total=Sum("amount")).order_by("-total")
        )
        expenses_total = sum((D(e["total"]) for e in expenses), ZERO_DEC)
        write_offs = D(WriteOff.objects.filter(status="approved", approved_at__date__gte=date_from, approved_at__date__lte=date_to)
                       .aggregate(s=Sum("total_amount"))["s"])
        inv = Inventory.objects.filter(status="completed", completed_at__date__gte=date_from, completed_at__date__lte=date_to).aggregate(
            short=Sum("shortage_amount"), surplus=Sum("surplus_amount"))
        gross = revenue - cost
        net = gross - expenses_total - write_offs - D(inv["short"]) + D(inv["surplus"])
        return Response({
            "date_from": date_from,
            "date_to": date_to,
            "summary": {
                "revenue": r2(revenue), "cost": r2(cost), "gross_profit": r2(gross), "expenses": r2(expenses_total),
                "write_offs": write_offs, "inventory_shortage": D(inv["short"]), "inventory_surplus": D(inv["surplus"]),
                "net_profit": r2(net),
            },
            "expenses_by_category": expenses,
            "rows": rows,
        })


class CashierReportView(ReportView):
    perm = "report.cashier"

    @extend_schema(parameters=[ReportPeriodSerializer], responses=PeriodReportSerializer)
    def get(self, request):
        from apps.sales.models import Sale, SaleReturn

        date_from, date_to, _ = _period(request)
        base = Sale.objects.annotate(sale_time=Coalesce("offline_occurred_at", "created_at")).filter(
            sale_time__date__range=(date_from, date_to),
        )
        rows = {}
        for r in base.values("cashier_id", "cashier__full_name", "cashier__username").annotate(
            count=Count("id", filter=Q(status__in=SALE_ACTIVE_STATUSES)),
            total=Sum("total_amount", filter=Q(status__in=SALE_ACTIVE_STATUSES)),
            discount=Sum(F("items_discount") + F("receipt_discount"), filter=Q(status__in=SALE_ACTIVE_STATUSES)),
            cancelled=Count("id", filter=Q(status="cancelled")),
        ):
            rows[r["cashier_id"]] = {
                "cashier_id": r["cashier_id"],
                "cashier": r["cashier__full_name"] or r["cashier__username"],
                "sales_count": r["count"],
                "sales_total": D(r["total"]),
                "discount_total": D(r["discount"]),
                "average_check": r2(D(r["total"]) / r["count"]) if r["count"] else ZERO_DEC,
                "cancelled_count": r["cancelled"],
                "returns_total": ZERO_DEC,
            }
        returns = SaleReturn.objects.filter(created_at__date__gte=date_from, created_at__date__lte=date_to)
        for r in returns.values("user_id", "user__full_name", "user__username").annotate(total=Sum("total_amount")):
            # Davrda sotuvi bo'lmagan, lekin qaytarish qilgan xodim ham hisobotga chiqadi
            row = rows.setdefault(r["user_id"], {
                "cashier_id": r["user_id"],
                "cashier": r["user__full_name"] or r["user__username"],
                "sales_count": 0,
                "sales_total": ZERO_DEC,
                "discount_total": ZERO_DEC,
                "average_check": ZERO_DEC,
                "cancelled_count": 0,
                "returns_total": ZERO_DEC,
            })
            row["returns_total"] = D(r["total"])
        return Response({"date_from": date_from, "date_to": date_to, "rows": sorted(rows.values(), key=lambda x: -x["sales_total"])})


class AbcReportView(ReportView):
    """ABC tahlil (tushum bo'yicha) va qotib qolgan tovarlar (?dead_days=30)."""

    perm = "report.sales"

    @extend_schema(parameters=[AbcReportParamsSerializer], responses=AbcReportSerializer)
    def get(self, request):
        from apps.catalog.models import Product

        date_from, date_to, params = _period(request, 90, serializer_class=AbcReportParamsSerializer)
        rows = _profit_rows(date_from, date_to, "product_id", "product__name")
        rows.sort(key=lambda x: (x["revenue"], str(x["id"])), reverse=True)
        # Ulush faqat musbat sof tushum bo'yicha: faqat qaytarilgan (manfiy) tovarlar guruhlarni buzmasin
        total = sum((r["revenue"] for r in rows if r["revenue"] > 0), ZERO_DEC) or Decimal("1")
        cum = ZERO_DEC
        for r in rows:
            if r["revenue"] > 0:
                cum += r["revenue"]
            share = cum * 100 / total
            r["share_percent"] = r2(r["revenue"] * 100 / total)
            r["cumulative_percent"] = r2(share)
            r["abc"] = "A" if r["revenue"] > 0 and share <= 80 else ("B" if r["revenue"] > 0 and share <= 95 else "C")
            if not request.user.has_code("report.profit"):
                r.pop("cost"), r.pop("profit"), r.pop("margin_percent")
        dead_days = params["dead_days"]
        since = timezone.now() - timedelta(days=dead_days)
        dead = (
            Product.objects.filter(is_active=True, stock__quantity__gt=0)
            .annotate(last_sale=Max("sale_items__sale__created_at", filter=Q(sale_items__sale__status__in=SALE_ACTIVE_STATUSES)))
            .filter(Q(last_sale__lt=since) | Q(last_sale__isnull=True))
            .values("id", "name", "last_sale", stock_quantity=F("stock__quantity"))
            .order_by("last_sale")[:200]
        )
        return Response({"date_from": date_from, "date_to": date_to, "rows": rows, "dead_stock": list(dead)})


class StockReportView(ReportView):
    perm = "report.stock"

    @extend_schema(responses=inline_serializer("StockReport", fields={
        "total_value": serializers.DecimalField(max_digits=20, decimal_places=2, allow_null=True),
        "products_in_stock": serializers.IntegerField(),
        "by_category": serializers.ListField(child=serializers.DictField()),
        "low_stock": serializers.ListField(child=serializers.DictField()),
        "expiring": serializers.ListField(child=serializers.DictField()),
    }))
    def get(self, request):
        from apps.catalog.models import Product
        from apps.inventory.models import Batch

        value_expr = ExpressionWrapper(F("stock__quantity") * F("cost_price"), output_field=DecimalField(max_digits=20, decimal_places=2))
        batches = Batch.objects.filter(stock__quantity__gt=0)
        by_category = list(
            batches.values("product__category__name").annotate(value=Coalesce(Sum(value_expr), ZERO_DEC), items=Count("product", distinct=True))
            .order_by("-value")
        )
        today = timezone.localdate()
        from apps.core.models import Store

        warn = today + timedelta(days=Store.load().expiry_warning_days)
        low = Product.objects.filter(is_active=True, min_stock__gt=0, stock__quantity__lt=F("min_stock")).values(
            "id", "name", "min_stock", stock_quantity=F("stock__quantity"))
        expiring = batches.filter(expiry_date__lte=warn).select_related("product", "stock").order_by("expiry_date")
        # Tannarxdagi qiymatlar faqat `stock.view_cost` ruxsati borlarga (StockBalanceView bilan bir xil qoida)
        show_cost = request.user.has_code("stock.view_cost")
        if not show_cost:
            for c in by_category:
                c["value"] = None
            # Qiymat bo'yicha tartib ham tannarx haqida ma'lumot beradi
            by_category.sort(key=lambda c: (-c["items"], c["product__category__name"] or ""))
        return Response({
            "total_value": r2(D(batches.aggregate(v=Sum(value_expr))["v"])) if show_cost else None,
            "products_in_stock": Product.objects.filter(stock__quantity__gt=0).count(),
            "by_category": by_category,
            "low_stock": list(low[:500]),
            "expiring": [
                {
                    "batch_id": b.id, "product_id": b.product_id, "product": b.product.name, "expiry_date": b.expiry_date,
                    "days_left": (b.expiry_date - today).days, "remaining_quantity": b.remaining_quantity,
                    "value": r2(b.remaining_quantity * b.cost_price) if show_cost else None,
                }
                for b in expiring[:500]
            ],
        })


class StockBalanceView(ReportView):
    """Har bir tovarning umumiy qoldig'i (barcha partiyalar) va jami ko'rsatkichlar.

    Filtrlar: search, category, in_stock=1 (faqat qoldig'i borlar), low=1 (kam qolganlar), ordering.
    Tannarx ustunlari faqat `stock.view_cost` ruxsati borlarga ko'rsatiladi.
    """

    perm = "product.view"
    # API nomi -> annotatsiya/maydon
    ORDERING = {"name": "name", "stock_quantity": "on_hand", "cost_value": "cost_value", "retail_value": "retail_value"}

    def get(self, request):
        from django.db.models import OuterRef, Subquery

        from apps.catalog.models import Product, ProductPrice
        from apps.inventory.models import BatchStock

        from .pagination import DefaultPagination

        money = DecimalField(max_digits=20, decimal_places=2)
        # Tannarxdagi qiymat: partiya qoldiqlari (BatchStock) × partiya tannarxi
        batch_value = (
            BatchStock.objects.filter(product=OuterRef("pk"), quantity__gt=0)
            .values("product")
            .annotate(v=Sum(ExpressionWrapper(F("quantity") * F("batch__cost_price"), output_field=money)))
            .values("v")
        )
        retail = (
            ProductPrice.objects.filter(package__product=OuterRef("pk"), package__is_base=True, price_type__is_default=True)
            .order_by("min_quantity")
            .values("price")[:1]
        )
        qs = (
            Product.objects.filter(is_active=True)
            .select_related("category", "unit")
            .annotate(
                # Umumiy qoldiq — Stock modelidan
                on_hand=Coalesce(F("stock__quantity"), ZERO_DEC, output_field=DecimalField(max_digits=12, decimal_places=3)),
                cost_value=Coalesce(Subquery(batch_value, output_field=money), ZERO_DEC),
                retail_price=Subquery(retail, output_field=money),
            )
            .annotate(
                retail_value=Coalesce(
                    ExpressionWrapper(F("on_hand") * F("retail_price"), output_field=money), ZERO_DEC
                )
            )
        )
        p = request.query_params
        if p.get("search"):
            s = p["search"].strip()
            qs = qs.filter(Q(name__icontains=s) | Q(sku__icontains=s) | Q(packages__barcodes__barcode=s)).distinct()
        params = _query_params(request, StockBalanceParamsSerializer)  # noto'g'ri category -> 400
        if params.get("category"):
            qs = qs.filter(category_id=params["category"])
        if p.get("in_stock") in ("1", "true"):
            qs = qs.filter(on_hand__gt=0)
        if p.get("low") in ("1", "true"):
            qs = qs.filter(min_stock__gt=0, on_hand__lt=F("min_stock"))

        totals = qs.aggregate(cost=Sum("cost_value"), retail=Sum("retail_value"))
        by_unit = list(
            qs.filter(on_hand__gt=0).values("unit__short_name")
            .annotate(quantity=Sum("on_hand"), products=Count("id")).order_by("-products")
        )
        show_cost = request.user.has_code("stock.view_cost")
        summary = {
            "products": qs.count(),
            "in_stock": qs.filter(on_hand__gt=0).count(),
            "out_of_stock": qs.filter(on_hand__lte=0).count(),
            "low_stock": qs.filter(min_stock__gt=0, on_hand__lt=F("min_stock")).count(),
            "retail_value": D(totals["retail"]),
            "cost_value": r2(D(totals["cost"])) if show_cost else None,
            "by_unit": [
                {"unit": u["unit__short_name"], "quantity": u["quantity"], "products": u["products"]} for u in by_unit
            ],
        }

        ordering = p.get("ordering") or ""
        field = self.ORDERING.get(ordering.lstrip("-"), "name")
        qs = qs.order_by(("-" if ordering.startswith("-") and ordering.lstrip("-") in self.ORDERING else "") + field, "id")
        paginator = DefaultPagination()
        page = paginator.paginate_queryset(qs, request, view=self)
        rows = [
            {
                "id": x.id,
                "name": x.name,
                "sku": x.sku,
                "category_name": x.category.name if x.category else None,
                "unit": x.unit.short_name,
                "stock_quantity": x.on_hand,
                "min_stock": x.min_stock,
                "is_low": x.min_stock > 0 and x.on_hand < x.min_stock,
                "retail_price": x.retail_price,
                "retail_value": r2(x.retail_value),
                "cost_value": r2(x.cost_value) if show_cost else None,
            }
            for x in page
        ]
        resp = paginator.get_paginated_response(rows)
        resp.data["summary"] = summary
        return resp
