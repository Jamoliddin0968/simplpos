"""JWT + do'kon: token faqat o'zi berilgan do'kon ichida amal qiladi.
Token parol versiyasiga ham bog'langan: parol o'zgarsa, avval berilgan tokenlar bekor bo'ladi."""

import hashlib

from django.contrib.auth import get_user_model

from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import InvalidToken
from rest_framework_simplejwt.serializers import TokenRefreshSerializer
from rest_framework_simplejwt.settings import api_settings as jwt_settings

from apps.shops.schema import current_shop_code, is_enabled


def check_token_shop(token) -> None:
    if is_enabled() and token.get("shop") != current_shop_code():
        raise InvalidToken("Token boshqa do'konga tegishli. Qaytadan kiring.")


PASSWORD_CLAIM = "pwv"


def password_version(user) -> str:
    """Parol xeshidan qisqa iz (xeshning o'zi tokenga yozilmaydi)."""
    return hashlib.sha256(user.password.encode()).hexdigest()[:16]


def check_token_password(token, user) -> None:
    # Claim'siz eski tokenlar o'z muddati tugaguncha qabul qilinadi
    claim = token.get(PASSWORD_CLAIM)
    if claim is not None and claim != password_version(user):
        raise InvalidToken("Parol o'zgargan. Qaytadan kiring.")


class ShopJWTAuthentication(JWTAuthentication):
    def get_validated_token(self, raw_token):
        token = super().get_validated_token(raw_token)
        check_token_shop(token)
        return token

    def get_user(self, validated_token):
        user = super().get_user(validated_token)
        check_token_password(validated_token, user)
        return user


class ShopTokenRefreshSerializer(TokenRefreshSerializer):
    def validate(self, attrs):
        refresh = self.token_class(attrs["refresh"])
        check_token_shop(refresh)
        user = get_user_model().objects.filter(**{jwt_settings.USER_ID_FIELD: refresh.get(jwt_settings.USER_ID_CLAIM)}).first()
        if user is None or not user.is_active:
            raise InvalidToken("Foydalanuvchi topilmadi yoki nofaol.")
        check_token_password(refresh, user)
        return super().validate(attrs)
