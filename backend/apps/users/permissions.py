from rest_framework.permissions import SAFE_METHODS, BasePermission

# Kalit qiymati shu bo'lsa — faqat autentifikatsiya yetarli (ochiqligi ataylab belgilangan)
AUTHENTICATED = None


class HasRolePermission(BasePermission):
    """
    View'da `required_perms` lug'ati bo'ladi: {action: code}.
    Kalitlar: action nomi ("list", "create", "receive"...), "read" (barcha SAFE metodlar),
    "write" (qolganlari) yoki "*" (hammasi). Qiymat `AUTHENTICATED` (None) bo'lsa — faqat autentifikatsiya.

    Xavfsiz sukut: `required_perms` yozilmagan yoki so'rovga mos kalit topilmagan view yopiq (403).
    Yangi view'da lug'atni unutish uni hammaga ochib qo'ymaydi.
    """

    message = "Bu amal uchun ruxsatingiz yo'q."

    def has_permission(self, request, view):
        if not request.user or not request.user.is_authenticated:
            return True  # autentifikatsiyani IsAuthenticated tekshiradi (401)
        perms = getattr(view, "required_perms", None)
        if perms is None:
            return False
        action = getattr(view, "action", None)
        for key in (action, "read" if request.method in SAFE_METHODS else "write", "*"):
            if key is not None and key in perms:
                code = perms[key]
                return code is AUTHENTICATED or request.user.has_code(code)
        return False
