from decimal import Decimal

import pytest
from rest_framework.test import APIClient

from apps.cashbox.models import PaymentMethod, Shift
from apps.cashbox.services import close_shift, expected_by_method, shift_report
from apps.core.exceptions import BusinessError
from apps.customers.services import cancel_payment, receive_payment
from apps.suppliers.models import Supplier
from apps.suppliers.services import cancel_supplier_payment, pay_supplier

pytestmark = pytest.mark.django_db


def test_close_api_validates_counts_for_every_payment_method(shop, admin):
    shift = shop["shift"]
    client = APIClient()
    client.force_authenticate(admin)
    url = f"/api/v1/shifts/{shift.pk}/close/"

    assert client.post(url, {"actual": {}}, format="json").status_code == 400
    actual = {str(mid): str(expected) for mid, expected in expected_by_method(shift).items()}
    assert client.post(url, {"actual": {**actual, "bogus": "0"}}, format="json").status_code == 400
    shift.refresh_from_db()
    assert shift.status == Shift.Status.OPEN
    assert not shift.closings.exists()

    response = client.post(url, {"actual": actual}, format="json")
    assert response.status_code == 200
    assert len(response.data["by_method"]) == len(actual)


def test_closed_shift_preserves_settlement_when_new_payment_method_is_added(shop, cashier, cash):
    shift = shop["shift"]
    actual = {**expected_by_method(shift), cash.pk: Decimal("99000")}
    closed = close_shift(shift, cashier, actual)
    report = shift_report(closed)
    cash_row = next(row for row in report["by_method"] if row["payment_method_id"] == cash.pk)
    assert cash_row["difference"] == Decimal("-1000")

    PaymentMethod.objects.create(name="New terminal", type=PaymentMethod.Type.CARD)
    assert shift_report(closed)["by_method"] == report["by_method"]


@pytest.mark.parametrize("direction", ["customer", "supplier"])
def test_closed_shift_rejects_payment_writes_with_stale_open_shift(shop, cashier, cash, direction):
    shift = shop["shift"]
    if direction == "customer":
        create_payment = receive_payment
        cancel = cancel_payment
        party = shop["customer"]
    else:
        create_payment = pay_supplier
        cancel = cancel_supplier_payment
        party = Supplier.objects.create(name="Settlement supplier")

    payment = create_payment(party, payment_method=cash, amount=1000, user=cashier, shift=shift)
    closed = close_shift(shift, cashier, expected_by_method(shift))
    before = shift_report(closed)

    with pytest.raises(BusinessError):
        create_payment(party, payment_method=cash, amount=1000, user=cashier, shift=shift)
    with pytest.raises(BusinessError):
        cancel(payment, user=cashier)

    payment.refresh_from_db()
    assert payment.status == payment.Status.ACTIVE
    assert shift_report(closed) == before
