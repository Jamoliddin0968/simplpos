"""Sotuv: hisoblash (quote), chek yaratish, bekor qilish, qaytarish."""

from dataclasses import dataclass, field
from datetime import timedelta
from decimal import Decimal

from django.db import IntegrityError, transaction
from django.db.models import Sum
from django.utils import timezone

from apps.cashbox.models import PaymentMethod, Shift
from apps.cashbox.services import require_cashier
from apps.catalog.models import PriceType, ProductBarcode, ProductPackage, ProductPrice
from apps.catalog.services import find_by_code, resolve_price
from apps.core.exceptions import BusinessError
from apps.core.models import DocumentSequence
from apps.core.utils import ZERO, D, audit, r2, r3, vat_from_gross
from apps.customers.models import Customer, CustomerTransaction
from apps.customers.services import allocate_fifo, lock_customer, post_transaction
from apps.inventory.models import StockMovement
from apps.inventory.services import DocRef, deduct_fefo, lock_products, return_to_batch, settle_negative_batches
from apps.promotions.services import active_promotions, apply_line_promotions, best_receipt_promotion

from .models import FiscalReceipt, Sale, SaleItem, SaleItemBatch, SaleItemMarking, SalePayment, SaleReturn, SaleReturnItem

HUNDRED = Decimal("100")


@dataclass
class Line:
    package: ProductPackage
    quantity: Decimal
    manual_discount: Decimal = ZERO
    marking_codes: list[str] = field(default_factory=list)
    offline_ratio: Decimal | None = None
    offline_vat: Decimal | None = None
    # hisoblanadi
    unit_price: Decimal = ZERO
    promotion: object = None
    promo_discount: Decimal = ZERO
    discount: Decimal = ZERO
    total: Decimal = ZERO
    net_total: Decimal = ZERO  # chek chegirmasi ulushi ayrilgan
    vat_amount: Decimal = ZERO

    @property
    def product(self):
        return self.package.product

    @property
    def ratio(self):
        return self.offline_ratio if self.offline_ratio is not None else self.package.ratio

    @property
    def base_quantity(self):
        return r3(self.quantity * self.ratio)

    @property
    def gross(self):
        return r2(self.quantity * self.unit_price)


@dataclass
class Quote:
    lines: list[Line]
    price_type: PriceType
    customer: Customer | None
    subtotal: Decimal
    items_discount: Decimal
    receipt_promotion: object
    receipt_discount: Decimal
    total: Decimal
    vat_amount: Decimal
    needs_approval: bool


# Quote har savat o'zgarishida chaqiriladi: qadoqlar bitta so'rovda, kerakli bog'lanishlar bilan yuklanadi
# (kategoriya zanjiri — aksiyalar uchun, unit — kasr tekshiruvi, stock — javobdagi qoldiq).
_PACKAGE_RELATED = ("product__category__parent__parent", "product__unit", "product__stock")


def _parse_lines(items) -> list[Line]:
    items = list(items)
    package_ids = {int(raw["package_id"]) for raw in items if raw.get("package_id")}
    packages = {
        p.id: p
        for p in ProductPackage.objects.select_related(*_PACKAGE_RELATED).filter(
            pk__in=package_ids, is_active=True, product__is_active=True
        )
    } if package_ids else {}
    codes = {str(raw["barcode"]).strip() for raw in items if not raw.get("package_id") and raw.get("barcode")}
    by_barcode = {
        bc.barcode: bc.package
        for bc in ProductBarcode.objects.select_related(*(f"package__{r}" for r in _PACKAGE_RELATED)).filter(
            barcode__in=codes, package__is_active=True
        )
    } if codes else {}
    lines = []
    for raw in items:
        if raw.get("package_id"):
            pkg = packages.get(int(raw["package_id"]))
            if not pkg:
                raise BusinessError("Tovar qadog'i topilmadi.")
            quantity = D(raw.get("quantity", 1))
        elif raw.get("barcode"):
            pkg = by_barcode.get(str(raw["barcode"]).strip())
            if pkg is not None:
                quantity = D(raw.get("quantity", 1))
            else:  # tarozi shtrix-kodi va h.k. — umumiy qidiruv
                scan = find_by_code(raw["barcode"])
                pkg = scan.package
                quantity = scan.quantity if scan.quantity is not None else D(raw.get("quantity", 1))
        else:
            raise BusinessError("Har bir qatorda package_id yoki barcode bo'lishi kerak.")
        quantity = r3(quantity)
        if quantity <= 0:
            raise BusinessError("Miqdor musbat bo'lishi kerak.")
        if not pkg.product.unit.allow_fraction and not pkg.product.is_weighted and quantity != quantity.to_integral_value():
            raise BusinessError(f"'{pkg.product.name}' kasr miqdorda sotilmaydi.")
        lines.append(
            Line(
                package=pkg,
                quantity=quantity,
                manual_discount=r2(raw.get("discount_amount") or 0),
                marking_codes=[c.strip() for c in raw.get("marking_codes") or [] if c and c.strip()],
            )
        )
    if not lines:
        raise BusinessError("Chek bo'sh.")
    return lines


def _check_discount(user, approver, manual, base) -> bool:
    """True — tasdiq kerak bo'lgan chegirma."""
    if manual < 0:
        raise BusinessError("Chegirma manfiy bo'lishi mumkin emas.")
    if manual == 0:
        return False
    if manual > base:
        raise BusinessError("Chegirma summadan katta bo'lishi mumkin emas.")
    may_discount = user.has_code("sale.discount")
    if not may_discount and not approver:
        raise BusinessError("Chegirma berishga ruxsatingiz yo'q.")
    pct = manual * HUNDRED / base if base else HUNDRED
    return not may_discount or pct > user.max_discount_percent


def _resolve_prices(lines: list[Line], price_type: PriceType) -> None:
    """`catalog.services.resolve_price` qoidasi, lekin barcha qatorlar narxi bitta so'rovda.
    Xotirada topilmasa — asl funksiya (aniq xato xabari bilan) chaqiriladi."""
    default = PriceType.default()
    type_ids = [price_type.id, default.id] if price_type and price_type.id != default.id else [default.id]
    tiers: dict[tuple[int, int], list] = {}
    for row in ProductPrice.objects.filter(
        package_id__in={line.package.id for line in lines}, price_type_id__in=type_ids
    ).order_by("min_quantity"):
        tiers.setdefault((row.package_id, row.price_type_id), []).append(row)
    for line in lines:
        need = max(D(line.quantity), Decimal("0.001"))
        price = None
        for type_id in type_ids:
            matching = [t for t in tiers.get((line.package.id, type_id), []) if t.min_quantity <= need]
            if matching:
                price = matching[-1].price
                break
        if price is None:
            fallback = tiers.get((line.package.id, default.id))
            price = fallback[0].price if fallback else resolve_price(line.package, price_type, line.quantity)
        line.unit_price = price


def calculate(*, user, items, customer_id=None, receipt_discount=ZERO, approver=None) -> Quote:
    customer = Customer.objects.select_related("price_type").filter(pk=customer_id, is_active=True).first() if customer_id else None
    if customer_id and not customer:
        raise BusinessError("Mijoz topilmadi.")
    price_type = (customer.price_type if customer and customer.price_type_id else None) or PriceType.default()
    lines = _parse_lines(items)
    from .models import OfflineStock

    reserved = {
        row.product_id: row.remaining
        for row in OfflineStock.objects.filter(
            lease__active=True, product_id__in={line.product.id for line in lines},
        )
    }
    if reserved:
        from apps.inventory.services import current_stock

        balances = {}
        for line in lines:
            if line.product.id in reserved:
                if line.product.id not in balances:
                    balances[line.product.id] = current_stock(line.product) - reserved[line.product.id]
                balances[line.product.id] -= line.base_quantity
                if balances[line.product.id] < 0:
                    raise BusinessError(f"'{line.product.name}' qoldig‘i oflayn kassa uchun band.")
    _resolve_prices(lines, price_type)
    apply_line_promotions(lines, promos := active_promotions())

    needs_approval = False
    for line in lines:
        after_promo = line.gross - line.promo_discount
        needs_approval |= _check_discount(user, approver, line.manual_discount, after_promo) if line.manual_discount else False
        line.discount = r2(line.promo_discount + line.manual_discount)
        line.total = r2(line.gross - line.discount)

    subtotal = r2(sum((l.gross for l in lines), ZERO))
    items_discount = r2(sum((l.discount for l in lines), ZERO))
    after_items = subtotal - items_discount
    receipt_promo, promo_disc = best_receipt_promotion(after_items, promos)
    manual_receipt = r2(receipt_discount)
    if manual_receipt:
        needs_approval |= _check_discount(user, approver, manual_receipt, after_items - promo_disc)
    receipt_total_disc = r2(promo_disc + manual_receipt)
    total = r2(after_items - receipt_total_disc)
    if total < 0:
        raise BusinessError("Chek summasi manfiy bo'lib qoldi.")

    # Chek chegirmasini qatorlarga proporsional taqsimlash (QQS va qaytarish uchun)
    accumulated = distributed = ZERO
    for line in lines:
        accumulated += line.total
        cumulative_discount = r2(receipt_total_disc * accumulated / after_items) if after_items else ZERO
        share = cumulative_discount - distributed
        distributed = cumulative_discount
        line.net_total = r2(line.total - share)
        line.vat_amount = vat_from_gross(line.net_total, line.product.vat_percent)

    if needs_approval:
        if not approver:
            raise BusinessError("Chegirma limitdan oshdi — menejer tasdig'i kerak.", code="discount_approval_required")
        if not approver.has_code("sale.discount_unlimited"):
            raise BusinessError("Tasdiqlovchida chegirmani tasdiqlash ruxsati yo'q.")
    return Quote(
        lines=lines,
        price_type=price_type,
        customer=customer,
        subtotal=subtotal,
        items_discount=items_discount,
        receipt_promotion=receipt_promo,
        receipt_discount=receipt_total_disc,
        total=total,
        vat_amount=r2(sum((l.vat_amount for l in lines), ZERO)),
        needs_approval=needs_approval,
    )


@transaction.atomic
def create_sale(*, user, shift: Shift, items, payments, customer_id=None, receipt_discount=ZERO,
                approver=None, debt_due_date=None, note="", idempotency_key=None, request_fingerprint="",
                offline_lease=None, offline_occurred_at=None, offline_catalog=None, expected_total=None) -> Sale:
    shift = Shift.objects.select_for_update().get(pk=shift.pk)
    require_cashier(shift, user)
    if offline_lease is None:
        from .models import OfflineLease

        if OfflineLease.objects.filter(shift=shift, active=True).exists():
            raise BusinessError("Bu smena oflayn kassaga biriktirilgan.")
        q = calculate(user=user, items=items, customer_id=customer_id, receipt_discount=receipt_discount, approver=approver)
    else:
        from .offline import offline_quote

        q = offline_quote(offline_lease, items, offline_catalog)
    # Kassada ko'rsatilgan summa (oxirgi quote) bilan serverdagi summa farq qilsa — jimgina nasiyaga
    # aylantirmaymiz: kassir yangi summani ko'rib, qayta tasdiqlashi kerak.
    if expected_total is not None and r2(expected_total) != q.total:
        raise BusinessError(
            f"Chek summasi o'zgardi: kassada {r2(expected_total)}, hozir {q.total}. Summani tekshirib, qayta yuboring.",
            code="total_changed",
        )

    # To'lovlar
    methods = {m.id: m for m in (
        PaymentMethod.objects.filter(is_active=True) if offline_lease is None else
        PaymentMethod.objects.filter(pk__in=[method["id"] for method in offline_lease.methods])
    )}
    offline_methods = {method["id"]: method for method in offline_lease.methods} if offline_lease else {}
    pay_rows, paid = [], ZERO
    for p in payments or []:
        method = methods.get(int(p["payment_method_id"]))
        if not method:
            raise BusinessError("To'lov usuli topilmadi.")
        amount = r2(p.get("amount") or 0)
        if amount < 0:
            raise BusinessError("To'lov manfiy bo'lishi mumkin emas.")
        if amount == 0:
            continue
        received = r2(p["received_amount"]) if p.get("received_amount") not in (None, "") else None
        change = ZERO
        method_type = offline_methods.get(method.pk, {}).get("type", method.type)
        if method_type == PaymentMethod.Type.CASH and received is not None:
            if received < amount:
                raise BusinessError("Berilgan naqd summadan kam.")
            change = r2(received - amount)
        if offline_methods.get(method.pk, {}).get("requires_reference", method.requires_reference) and not p.get("transaction_ref"):
            raise BusinessError(f"'{method.name}' uchun tranzaksiya raqami kerak.")
        pay_rows.append((method, amount, received, change, p.get("transaction_ref") or ""))
        paid += amount
    paid = r2(paid)
    if paid > q.total:
        raise BusinessError("To'lov chek summasidan oshib ketdi.")
    debt = r2(q.total - paid)

    customer = None
    if debt > 0:
        if offline_lease is not None:
            raise BusinessError("Oflayn sotuv to‘liq to‘lanishi kerak.")
        if not q.customer:
            raise BusinessError("Nasiya uchun mijozni tanlang.")
        if not user.has_code("sale.debt"):
            raise BusinessError("Nasiya berishga ruxsatingiz yo'q.")
        customer = lock_customer(q.customer.pk)
        if customer.debt_limit is not None and customer.debt_balance + debt > customer.debt_limit:
            if not (user.has_code("debt.limit_override") or (approver and approver.has_code("debt.limit_override"))):
                raise BusinessError(
                    f"Qarz limiti oshadi: limit {customer.debt_limit}, joriy qarz {customer.debt_balance}.",
                    code="debt_limit_exceeded",
                )
        # Muddat: chekda ko'rsatilgani > mijozning standart muddati > do'kon standarti. Muddatsiz nasiya
        # hech qachon "muddati o'tgan" bo'lmaydi (eslatma ham, hisobot ham yo'q), shuning uchun doim qo'yiladi.
        if debt_due_date:
            if debt_due_date < timezone.localdate():
                raise BusinessError("Nasiya muddati o'tgan sana bo'lishi mumkin emas.")
        else:
            from apps.core.models import Store

            days = customer.default_debt_days or Store.load().default_debt_days
            debt_due_date = timezone.localdate() + timedelta(days=days)

    products = lock_products([line.product.id for line in q.lines])
    sale = Sale.objects.create(
        number=DocumentSequence.next("sale"),
        offline_lease=offline_lease,
        offline_occurred_at=offline_occurred_at,
        shift=shift,
        cashier=user,
        customer=q.customer,
        price_type=q.price_type,
        subtotal=q.subtotal,
        items_discount=q.items_discount,
        receipt_discount=q.receipt_discount,
        receipt_promotion=q.receipt_promotion,
        discount_approved_by=approver if q.needs_approval else None,
        total_amount=q.total,
        vat_amount=q.vat_amount,
        paid_amount=paid,
        debt_amount=debt,
        debt_due_date=debt_due_date if debt > 0 else None,
        note=note,
        idempotency_key=idempotency_key,
        request_fingerprint=request_fingerprint,
    )

    for line in q.lines:
        product = products[line.product.id]
        if offline_lease is None and product.requires_marking:
            need = int(line.quantity)
            if len(line.marking_codes) != need:
                raise BusinessError(f"'{product.name}' uchun {need} ta markirovka kodi skanerlanishi kerak.")
        item = SaleItem.objects.create(
            sale=sale,
            product=product,
            package=line.package,
            quantity=line.quantity,
            ratio=line.ratio,
            base_quantity=line.base_quantity,
            unit_price=line.unit_price,
            discount_amount=line.discount,
            promotion=line.promotion,
            discount_approved_by=approver if (q.needs_approval and line.manual_discount) else None,
            total=line.total,
            net_total=line.net_total,
            ikpu_code=product.ikpu_code,
            ikpu_package_code=line.package.ikpu_package_code,
            vat_percent=line.offline_vat if line.offline_vat is not None else product.vat_percent,
            vat_amount=line.vat_amount,
        )
        taken = deduct_fefo(product, line.base_quantity, mtype=StockMovement.Type.SALE, user=user, doc=DocRef("sale", sale.id, item.id))
        cost = ZERO
        for batch, part in taken:
            SaleItemBatch.objects.create(sale_item=item, batch=batch, base_quantity=part, cost_price=batch.cost_price)
            cost += part * batch.cost_price
        item.cost_amount = r2(cost)
        item.save(update_fields=["cost_amount"])
        # Markirovkasiz tovarga yuborilgan kodlar saqlanmaydi (boshqa tovarning kodini band qilmasin)
        for code in line.marking_codes if product.requires_marking else ():
            try:
                with transaction.atomic():
                    SaleItemMarking.objects.create(sale_item=item, marking_code=code)
            except IntegrityError:
                raise BusinessError(f"Markirovka kodi allaqachon sotilgan: {code}")

    for method, amount, received, change, ref in pay_rows:
        SalePayment.objects.create(
            sale=sale, payment_method=method, amount=amount, received_amount=received, change_amount=change, transaction_ref=ref
        )

    if debt > 0:
        post_transaction(customer, CustomerTransaction.Type.SALE_DEBT, debt, user=user, doc_type="sale", doc_id=sale.id)
        allocate_fifo(customer)  # mijozda avans bo'lsa, darhol yopiladi

    FiscalReceipt.objects.create(type=FiscalReceipt.Type.SALE, sale=sale, cash_register=shift.cash_register)
    if q.needs_approval:
        audit(approver, "approve_discount", sale, new={"cashier": user.id, "discount": str(q.items_discount + q.receipt_discount)})
    return sale


@transaction.atomic
def cancel_sale(sale: Sale, *, user, reason: str) -> Sale:
    shift = Shift.objects.select_for_update().get(pk=sale.shift_id)
    customer = lock_customer(sale.customer_id) if sale.debt_amount > 0 else None
    sale = Sale.objects.select_for_update().get(pk=sale.pk)
    if sale.status == Sale.Status.CANCELLED:
        raise BusinessError("Chek allaqachon bekor qilingan.")
    if sale.status != Sale.Status.COMPLETED:
        raise BusinessError("Chekdan qaytarish qilingan — uni bekor qilib bo'lmaydi.")
    if shift.status != Shift.Status.OPEN:
        raise BusinessError("Smena yopilgan — faqat qaytarish qilish mumkin.")
    if sale.returns.exists():
        raise BusinessError("Chek bo'yicha qaytarish qilingan — bekor qilib bo'lmaydi.")
    if sale.debt_allocations.exists():
        raise BusinessError("Nasiyaga to'lov taqsimlangan — avval to'lovni bekor qiling.")
    items = list(sale.items.prefetch_related("batches__batch"))
    products = lock_products([i.product_id for i in items])
    for item in items:
        for sib in item.batches.all():
            return_to_batch(products[item.product_id], sib.batch, sib.base_quantity, mtype=StockMovement.Type.SALE_CANCEL,
                            user=user, doc=DocRef("sale", sale.id, item.id))
        item.markings.all().delete()
    # Hamma qator o'z partiyasiga qaytgandan keyin — qolgan manfiy partiyalarni yopish
    for product in products.values():
        settle_negative_batches(product, user=user, doc=DocRef("sale", sale.id))
    # Asl sotuv harakatlari "bekor qilingan" deb belgilanadi (qoldiq yuqoridagi teskari harakat bilan qaytdi)
    StockMovement.objects.filter(
        document_type="sale", document_id=sale.id, type=StockMovement.Type.SALE
    ).update(status=StockMovement.Status.CANCELLED)
    if customer is not None:
        post_transaction(customer, CustomerTransaction.Type.SALE_CANCEL, -sale.debt_amount, user=user, doc_type="sale", doc_id=sale.id)
    sale.status = Sale.Status.CANCELLED
    sale.cancelled_by = user
    sale.cancelled_at = timezone.now()
    sale.cancel_reason = reason
    sale.save()
    # Fiskal navbat: hali yuborilmagan sotuv cheki endi yuborilmaydi; yuborilgani uchun qaytarish cheki kerak
    sale.fiscal_receipts.filter(
        type=FiscalReceipt.Type.SALE, status__in=[FiscalReceipt.Status.PENDING, FiscalReceipt.Status.FAILED]
    ).update(status=FiscalReceipt.Status.CANCELLED, updated_at=timezone.now())
    if sale.fiscal_receipts.filter(type=FiscalReceipt.Type.SALE, status=FiscalReceipt.Status.SENT).exists():
        FiscalReceipt.objects.create(type=FiscalReceipt.Type.REFUND, sale=sale, cash_register=shift.cash_register)
    audit(user, "cancel", sale, new={"reason": reason})
    return sale


@transaction.atomic
def create_return(sale: Sale, *, user, shift: Shift, items, refund_method_id=None, reason: str) -> SaleReturn:
    shift = Shift.objects.select_for_update().get(pk=shift.pk)
    # Pul qaytarish shu smena kassasidan chiqadi — faqat uning hozirgi kassiri (sotuvdagi qoida bilan bir xil)
    require_cashier(shift, user)
    customer = lock_customer(sale.customer_id) if sale.debt_amount > 0 else None
    sale = Sale.objects.select_for_update().get(pk=sale.pk)
    if sale.status == Sale.Status.CANCELLED:
        raise BusinessError("Bekor qilingan chekdan qaytarib bo'lmaydi.")
    if sale.status == Sale.Status.RETURNED:
        raise BusinessError("Chek to'liq qaytarilgan.")
    if not items:
        raise BusinessError("Qaytariladigan tovarlarni tanlang.")

    sale_items = {i.id: i for i in SaleItem.objects.select_for_update().filter(sale=sale)}
    products = lock_products([i.product_id for i in sale_items.values()])
    ret = SaleReturn.objects.create(number=DocumentSequence.next("sale_return"), sale=sale, shift=shift, user=user, reason=reason)
    total = vat_total = ZERO
    for raw in items:
        item = sale_items.get(int(raw["sale_item_id"]))
        if not item:
            raise BusinessError("Qator bu chekka tegishli emas.")
        qty = r3(raw["quantity"])
        available = item.quantity - item.returned_quantity
        if qty <= 0 or qty > available:
            raise BusinessError(f"'{item.product}' uchun qaytarish miqdori noto'g'ri (mavjud: {available}).")
        returned_qty = item.returned_quantity + qty
        proportion = returned_qty / item.quantity
        previous = item.return_items.aggregate(amount=Sum("amount"), vat=Sum("vat_amount"), cost=Sum("cost_amount"))
        # Previous returns may have rounded each part separately. Never reverse an
        # earlier refund automatically, and use the actual returned batch quantities.
        cumulative_amount = r2(item.net_total * proportion)
        amount = max(ZERO, cumulative_amount - D(previous["amount"]))
        cumulative_vat = vat_from_gross(cumulative_amount, item.vat_percent)
        vat_amount = max(ZERO, cumulative_vat - D(previous["vat"]))
        batches = list(item.batches.select_related("batch").order_by("-id"))
        already_returned = sum((batch.returned_quantity for batch in batches), ZERO)
        target_base_qty = item.base_quantity if qty == available else r3(returned_qty * item.ratio)
        base_qty = max(ZERO, target_base_qty - already_returned)
        ri = SaleReturnItem.objects.create(
            sale_return=ret, sale_item=item, quantity=qty, base_quantity=base_qty, amount=amount,
            vat_amount=vat_amount,
        )
        # Partiyalarga qaytarish
        need = base_qty
        for sib in batches:
            if need <= 0:
                break
            part = min(sib.base_quantity - sib.returned_quantity, need)
            if part <= 0:
                continue
            return_to_batch(products[item.product_id], sib.batch, part, mtype=StockMovement.Type.SALE_RETURN,
                            user=user, doc=DocRef("sale_return", ret.id, ri.id))
            sib.returned_quantity += part
            sib.save(update_fields=["returned_quantity"])
            need -= part
        if need:
            raise BusinessError("Partiyalardagi qaytariladigan miqdor chek bilan mos emas.")
        cumulative_cost = r2(sum((batch.returned_quantity * batch.cost_price for batch in batches), ZERO))
        ri.cost_amount = max(ZERO, cumulative_cost - D(previous["cost"]))
        ri.save(update_fields=["cost_amount"])
        # Markirovka
        if item.product.requires_marking:
            codes = [c.strip() for c in raw.get("marking_codes") or [] if c and c.strip()]
            if len(codes) != int(qty):
                raise BusinessError(f"'{item.product}' uchun {int(qty)} ta markirovka kodi kerak.")
            updated = item.markings.filter(marking_code__in=codes, sale_return_item__isnull=True).update(sale_return_item=ri)
            if updated != len(codes):
                raise BusinessError("Markirovka kodlari bu chekdagi kodlarga mos emas.")
        item.returned_quantity = returned_qty
        item.save(update_fields=["returned_quantity"])
        total += amount
        vat_total += ri.vat_amount

    returned_products = {sale_items[int(raw["sale_item_id"])].product_id for raw in items}
    for product_id in sorted(returned_products):
        settle_negative_batches(products[product_id], user=user, doc=DocRef("sale_return", ret.id))

    total = r2(total)
    debt_reduction = min(total, sale.debt_remaining) if sale.debt_remaining > 0 else ZERO
    refund = r2(total - debt_reduction)
    refund_method = None
    if refund > 0:
        if not refund_method_id:
            raise BusinessError("Pul qaytarish usulini tanlang.")
        refund_method = PaymentMethod.objects.filter(pk=refund_method_id, is_active=True).first()
        if not refund_method:
            raise BusinessError("Pul qaytarish usuli topilmadi.")
    ret.total_amount = total
    ret.debt_reduction_amount = debt_reduction
    ret.refund_amount = refund
    ret.refund_method = refund_method
    ret.vat_amount = r2(vat_total)
    ret.save()
    fully = all(i.returned_quantity >= i.quantity for i in sale_items.values())
    sale.status = Sale.Status.RETURNED if fully else Sale.Status.PARTIALLY_RETURNED
    sale.save(update_fields=["status", "updated_at"])
    if debt_reduction > 0:
        sale.debt_paid_amount += debt_reduction
        sale.save(update_fields=["debt_paid_amount", "updated_at"])
        post_transaction(customer, CustomerTransaction.Type.SALE_RETURN, -debt_reduction, user=user, doc_type="sale_return", doc_id=ret.id)
    FiscalReceipt.objects.create(type=FiscalReceipt.Type.REFUND, sale=sale, sale_return=ret, cash_register=shift.cash_register)
    audit(user, "return", sale, new={"return": ret.number, "total": str(total)})
    return ret
