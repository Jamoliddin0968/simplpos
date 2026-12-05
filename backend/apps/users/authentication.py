"""JWT + do'kon: token faqat o'zi berilgan do'kon ichida amal qiladi."""

from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import InvalidToken
from rest_framework_simplejwt.serializers import TokenRefreshSerializer

from apps.shops.schema import current_shop_code, is_enabled


def check_token_shop(token) -> None:
    if is_enabled() and token.get("shop") != current_shop_code():
        raise InvalidToken("Token boshqa do'konga tegishli. Qaytadan kiring.")


class ShopJWTAuthentication(JWTAuthentication):
    def get_validated_token(self, raw_token):
        token = super().get_validated_token(raw_token)
        check_token_shop(token)
        return token


class ShopTokenRefreshSerializer(TokenRefreshSerializer):
    def validate(self, attrs):
        check_token_shop(self.token_class(attrs["refresh"]))
        return super().validate(attrs)
