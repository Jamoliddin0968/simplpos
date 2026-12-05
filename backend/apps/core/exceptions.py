from django.core.exceptions import ValidationError as DjangoValidationError
from django.db.models import ProtectedError
from rest_framework import status
from rest_framework.exceptions import APIException, ErrorDetail, Throttled, ValidationError
from rest_framework.response import Response
from rest_framework.views import exception_handler as drf_exception_handler


class BusinessError(APIException):
    """Biznes qoidasi buzilganda (400)."""

    status_code = status.HTTP_400_BAD_REQUEST
    default_detail = "Amalni bajarib bo'lmaydi."
    default_code = "business_error"


def exception_handler(exc, context):
    if isinstance(exc, DjangoValidationError):
        exc = ValidationError(exc.message_dict if hasattr(exc, "error_dict") else exc.messages)
    if isinstance(exc, ProtectedError):
        return Response(
            {"detail": "Bu yozuv boshqa hujjatlarda ishlatilgan, o'chirib bo'lmaydi. Uni nofaol qiling."},
            status=status.HTTP_409_CONFLICT,
        )
    if isinstance(exc, Throttled):
        wait = int(exc.wait or 60)
        exc.detail = ErrorDetail(f"Urinishlar juda ko'p. {wait} soniyadan keyin qayta urinib ko'ring.", "throttled")
    return drf_exception_handler(exc, context)
