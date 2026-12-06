from django.http import JsonResponse

from .models import Shop
from .schema import PUBLIC, activate, is_enabled

# Do'konsiz (public sxemada) ishlaydigan API manzillari:
# login (do'kon login bo'yicha aniqlanadi), saytdagi demo so'rovlar, Windows ilova yangilanishlari
SHOPLESS_API = ("/api/v1/auth/login/", "/api/v1/demo-requests/", "/api/v1/updates/")


def is_shopless(path: str) -> bool:
    return path.startswith(SHOPLESS_API)


class ShopMiddleware:
    """`X-Shop` sarlavhasi bo'yicha do'kon sxemasini yoqadi; javobdan keyin public'ga qaytaradi.

    Sarlavha frontend tomonidan login javobidagi do'kon kodidan qo'yiladi (foydalanuvchi uni yozmaydi).
    JWT dagi `shop` belgisi sarlavhaga mosligini `ShopJWTAuthentication` tekshiradi.
    """

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        request.shop = None
        if not is_enabled():
            return self.get_response(request)
        try:
            activate(PUBLIC)
            code = request.headers.get("X-Shop", "").strip().lower()
            if is_shopless(request.path) or not request.path.startswith("/api/v1/"):
                # Login, demo so'rovlar, yangilanishlar va /admin/ (platforma paneli) doim public'da:
                # aks holda do'kon xodimi X-Shop bilan platforma paneliga kira olardi.
                code = ""
            if code:
                shop = Shop.objects.filter(code=code).first()
                if shop is None:
                    return JsonResponse({"detail": "Do'kon topilmadi."}, status=404)
                if not shop.is_active:
                    return JsonResponse({"detail": "Do'kon bloklangan. Administratorga murojaat qiling."}, status=403)
                activate(shop.schema_name)
                request.shop = shop
            elif request.path.startswith("/api/v1/") and not is_shopless(request.path):
                return JsonResponse({"detail": "Do'kon aniqlanmadi. Qaytadan kiring."}, status=401)
            return self.get_response(request)
        finally:
            activate(PUBLIC)
