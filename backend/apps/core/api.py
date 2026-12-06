"""Do'kon sozlamalari, audit jurnali, dashboard va hisobotlar."""

from datetime import timedelta
from decimal import Decimal

from django.db.models import Count, DecimalField, ExpressionWrapper, F, Max, Q, Sum
from django.db.models.functions import Coalesce, TruncDate
from django.utils import timezone
from drf_spectacular.utils import extend_schema, inline_serializer
from rest_framework import mixins, serializers, viewsets
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.core.exceptions import BusinessError
from apps.core.utils import D, r2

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
            raise BusinessError("Sozlamalarni o'zgartirishga ruxsatingiz yo'q.")
        s = StoreSerializer(Store.load(), data=request.data, partial=True)
        s.is_valid(raise_exception=True)
        s.save()
        return Response(s.data)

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


class ReportPeriodSerializer(serializers.Serializer):
    date_from = serializers.DateField(required=False)
    date_to = serializers.DateField(required=False)


class PeriodReportSerializer(serializers.Serializer):
    date_from = serializers.DateField()
    date_to = serializers.DateField()
    rows = serializers.ListField(child=serializers.DictField())


class ProfitReportSerializer(PeriodReportSerializer):
    summary = serializers.DictField(child=serializers.FloatField())
    expenses_by_category = serializers.ListField(child=serializers.DictField())


class AbcReportSerializer(PeriodReportSerializer):
    dead_stock = serializers.ListField(child=serializers.DictField())


def _period(request, default_days=30):
    data = {key: request.query_params[key] for key in ("date_from", "date_to") if request.query_params.get(key)}
    period = ReportPeriodSerializer(data=data)
    period.is_valid(raise_exception=True)
    date_to = period.validated_data.get("date_to") or timezone.localdate()
    date_from = period.validated_data.get("date_from")
    if date_from is None:
        date_from = date_to - timedelta(days=min(default_days - 1, date_to.toordinal() - 1))
    if date_from > date_to:
        raise serializers.ValidationError({"date_to": "Tugash sanasi boshlanish sanasidan oldin bo'lmasligi kerak."})
    return date_from, date_to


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
    sold = {
        r[key]: r
        for r in _sale_items(date_from, date_to).values(key, label).annotate(
            qty=Sum("base_quantity"), revenue=Sum("net_total"), cost=Sum("cost_amount")
        )
    }
    returned = {
        r["k"]: r
        for r in _return_items(date_from, date_to).annotate(k=F(f"sale_item__{key}")).values("k").annotate(
            qty=Sum("base_quantity"), revenue=Sum("amount"), cost=Sum("cost_amount")
        )
    }
    rows = []
    for k, r in sold.items():
        ret = returned.get(k, {})
        revenue = D(r["revenue"]) - D(ret.get("revenue"))
        cost = D(r["cost"]) - D(ret.get("cost"))
        rows.append({
            "id": k,
            "name": r[label] or "—",
            "quantity": D(r["qty"]) - D(ret.get("qty")),
            "revenue": r2(revenue),
            "cost": r2(cost),
            "profit": r2(revenue - cost),
            "margin_percent": r2((revenue - cost) * 100 / revenue) if revenue else ZERO_DEC,
        })
    rows.sort(key=lambda x: x["profit"], reverse=True)
    return rows


class ReportView(APIView):
    perm = None

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)
        if self.perm and not request.user.has_code(self.perm):
            from rest_framework.exceptions import PermissionDenied

            raise PermissionDenied("Bu hisobot uchun ruxsatingiz yo'q.")


class DashboardView(ReportView):
    perm = "report.sales"

    @extend_schema(responses=inline_serializer("DashboardReport", fields={
        "today": serializers.DictField(),
        "month": serializers.DictField(),
        "today_gross_profit": serializers.FloatField(required=False),
        "debtors_total": serializers.FloatField(),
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

    @extend_schema(parameters=[ReportPeriodSerializer], responses=ProfitReportSerializer)
    def get(self, request):
        from apps.cashbox.models import Expense
        from apps.inventory.models import Inventory, WriteOff

        date_from, date_to = _period(request)
        group_by = request.query_params.get("group_by", "product")
        if group_by == "category":
            rows = _profit_rows(date_from, date_to, "product__category_id", "product__category__name")
        elif group_by == "day":
            rows = []
            sold = _sale_items(date_from, date_to).annotate(d=TruncDate("sale__created_at")).values("d").annotate(
                revenue=Sum("net_total"), cost=Sum("cost_amount"))
            ret = {r["d"]: r for r in _return_items(date_from, date_to).annotate(d=TruncDate("sale_return__created_at"))
                   .values("d").annotate(revenue=Sum("amount"), cost=Sum("cost_amount"))}
            for r in sold:
                rr = ret.get(r["d"], {})
                rev, cost = D(r["revenue"]) - D(rr.get("revenue")), D(r["cost"]) - D(rr.get("cost"))
                rows.append({"id": str(r["d"]), "name": str(r["d"]), "revenue": r2(rev), "cost": r2(cost), "profit": r2(rev - cost)})
            rows.sort(key=lambda x: x["id"])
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

        date_from, date_to = _period(request)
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
        for r in SaleReturn.objects.filter(created_at__date__gte=date_from, created_at__date__lte=date_to).values("user_id").annotate(
            total=Sum("total_amount")
        ):
            if r["user_id"] in rows:
                rows[r["user_id"]]["returns_total"] = D(r["total"])
        return Response({"date_from": date_from, "date_to": date_to, "rows": sorted(rows.values(), key=lambda x: -x["sales_total"])})


class AbcReportView(ReportView):
    """ABC tahlil (tushum bo'yicha) va qotib qolgan tovarlar (?dead_days=30)."""

    perm = "report.sales"

    @extend_schema(parameters=[ReportPeriodSerializer], responses=AbcReportSerializer)
    def get(self, request):
        from apps.catalog.models import Product

        date_from, date_to = _period(request, 90)
        rows = _profit_rows(date_from, date_to, "product_id", "product__name")
        rows.sort(key=lambda x: x["revenue"], reverse=True)
        total = sum((r["revenue"] for r in rows), ZERO_DEC) or Decimal("1")
        cum = ZERO_DEC
        for r in rows:
            cum += r["revenue"]
            share = cum * 100 / total
            r["share_percent"] = r2(r["revenue"] * 100 / total)
            r["cumulative_percent"] = r2(share)
            r["abc"] = "A" if share <= 80 else ("B" if share <= 95 else "C")
            if not request.user.has_code("report.profit"):
                r.pop("cost"), r.pop("profit"), r.pop("margin_percent")
        dead_days = int(request.query_params.get("dead_days") or 30)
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
        "total_value": serializers.FloatField(),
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
        return Response({
            "total_value": D(batches.aggregate(v=Sum(value_expr))["v"]),
            "products_in_stock": Product.objects.filter(stock__quantity__gt=0).count(),
            "by_category": by_category,
            "low_stock": list(low[:500]),
            "expiring": [
                {
                    "batch_id": b.id, "product_id": b.product_id, "product": b.product.name, "expiry_date": b.expiry_date,
                    "days_left": (b.expiry_date - today).days, "remaining_quantity": b.remaining_quantity,
                    "value": r2(b.remaining_quantity * b.cost_price),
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
        if p.get("category"):
            qs = qs.filter(category_id=p["category"])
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
            "cost_value": D(totals["cost"]) if show_cost else None,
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
