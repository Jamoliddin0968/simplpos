"""Joriy so'rovni kontekstda saqlaydi: audit jurnali IP manzilni har bir chaqiruvda `request` uzatmasdan oladi."""

from contextvars import ContextVar

from django.conf import settings

_current_request: ContextVar = ContextVar("current_request", default=None)


def current_request():
    return _current_request.get()


def client_ip(request) -> str | None:
    """Mijoz IP manzili. X-Forwarded-For faqat ishonchli proksi (Caddy) ortida o'qiladi — aks holda soxtalashtiriladi."""
    if getattr(settings, "USE_X_FORWARDED_FOR", False):
        forwarded = request.META.get("HTTP_X_FORWARDED_FOR", "").split(",")[0].strip()
        if forwarded:
            return forwarded
    return request.META.get("REMOTE_ADDR") or None


class RequestContextMiddleware:
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        token = _current_request.set(request)
        try:
            return self.get_response(request)
        finally:
            _current_request.reset(token)
