from rest_framework.permissions import SAFE_METHODS, BasePermission


class HasRolePermission(BasePermission):
    """
    View'da `required_perms` lug'ati bo'ladi: {action: code}.
    Kalitlar: action nomi ("list", "create", "receive"...), "read" (barcha SAFE metodlar),
    "write" (qolganlari) yoki "*" (hammasi). Mos kalit bo'lmasa — faqat autentifikatsiya yetarli.
    """

    message = "Bu amal uchun ruxsatingiz yo'q."

    def has_permission(self, request, view):
        perms = getattr(view, "required_perms", None)
        if not perms or not request.user or not request.user.is_authenticated:
            return True
        action = getattr(view, "action", None)
        code = perms.get(action)
        if code is None:
            code = perms.get("read" if request.method in SAFE_METHODS else "write")
        if code is None:
            code = perms.get("*")
        if code is None:
            return True
        return request.user.has_code(code)
