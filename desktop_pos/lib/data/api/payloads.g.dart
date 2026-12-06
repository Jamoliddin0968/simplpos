// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'payloads.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Map<String, dynamic> _$LoginRequestToJson(LoginRequest instance) =>
    <String, dynamic>{
      'username': instance.username,
      'password': instance.password,
    };

LoginResponse _$LoginResponseFromJson(Map<String, dynamic> json) =>
    LoginResponse(
      access: json['access'] as String?,
      refresh: json['refresh'] as String?,
      user: json['user'] as Map<String, dynamic>?,
    );

Map<String, dynamic> _$RefreshRequestToJson(RefreshRequest instance) =>
    <String, dynamic>{'refresh': instance.refresh};

RefreshResponse _$RefreshResponseFromJson(Map<String, dynamic> json) =>
    RefreshResponse(
      access: json['access'] as String?,
      refresh: json['refresh'] as String?,
    );

Map<String, dynamic> _$OpenShiftRequestToJson(OpenShiftRequest instance) =>
    <String, dynamic>{
      'cash_register': instance.cashRegister,
      'opening_cash': instance.openingCash,
    };

Map<String, dynamic> _$ShiftHandoverRequestToJson(
  ShiftHandoverRequest instance,
) => <String, dynamic>{
  'cashier': instance.cashier,
  'handover_cash': instance.handoverCash,
};

Map<String, dynamic> _$CloseShiftRequestToJson(CloseShiftRequest instance) =>
    <String, dynamic>{'actual': instance.actual, 'note': instance.note};

Map<String, dynamic> _$CreateCustomerRequestToJson(
  CreateCustomerRequest instance,
) => <String, dynamic>{'full_name': instance.fullName, 'phone': instance.phone};

Map<String, dynamic> _$InventoryCountRequestToJson(
  InventoryCountRequest instance,
) => <String, dynamic>{
  'id': instance.id,
  'actual_quantity': instance.actualQuantity,
};

LocalReadiness _$LocalReadinessFromJson(Map<String, dynamic> json) =>
    LocalReadiness(app: json['app'] as String, ready: json['ready'] as bool);
