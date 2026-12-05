import re

from rest_framework import serializers, status
from rest_framework.parsers import JSONParser
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.throttling import AnonRateThrottle
from rest_framework.views import APIView


from .models import DemoRequest


class DemoRequestSerializer(serializers.ModelSerializer):
    phone = serializers.CharField(max_length=32)
    language = serializers.ChoiceField(choices=("ru", "uz"))
    consent = serializers.BooleanField(write_only=True)

    class Meta:
        model = DemoRequest
        fields = ("name", "phone", "store", "language", "consent")

    def validate_phone(self, value):
        phone = re.sub(r"[\s()\-]", "", value)
        if not re.fullmatch(r"\+?998[0-9]{9}", phone):
            raise serializers.ValidationError("Enter a valid Uzbekistan phone number.")
        return "+" + phone.lstrip("+")

    def validate_consent(self, value):
        if not value:
            raise serializers.ValidationError("Consent is required.")
        return value

    def create(self, validated_data):
        validated_data.pop("consent")
        return super().create(validated_data)


class DemoRequestThrottle(AnonRateThrottle):
    scope = "marketing_demo"
    rate = "10/hour"


class DemoRequestView(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]
    parser_classes = [JSONParser]
    throttle_classes = [DemoRequestThrottle]
    serializer_class = DemoRequestSerializer

    def post(self, request):
        serializer = self.serializer_class(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(status=status.HTTP_201_CREATED)
