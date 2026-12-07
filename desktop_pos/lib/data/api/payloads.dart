import 'package:json_annotation/json_annotation.dart';

import 'package:simplpos_cashier/core/values.dart';

part 'payloads.g.dart';

@JsonSerializable(createFactory: false)
class LoginRequest {
  const LoginRequest(this.username, this.password);

  final String username;
  final String password;

  Json toJson() => _$LoginRequestToJson(this);
}

@JsonSerializable(createToJson: false)
class LoginResponse {
  const LoginResponse({this.access, this.refresh, this.user});

  final String? access;
  final String? refresh;
  final Json? user;

  factory LoginResponse.fromJson(Json json) => _$LoginResponseFromJson(json);
}

@JsonSerializable(createFactory: false)
class RefreshRequest {
  const RefreshRequest(this.refresh);

  final String refresh;

  Json toJson() => _$RefreshRequestToJson(this);
}

@JsonSerializable(createToJson: false)
class RefreshResponse {
  const RefreshResponse({this.access, this.refresh});

  final String? access;
  final String? refresh;

  factory RefreshResponse.fromJson(Json json) =>
      _$RefreshResponseFromJson(json);
}

@JsonSerializable(createFactory: false, fieldRename: FieldRename.snake)
class OpenShiftRequest {
  const OpenShiftRequest(this.cashRegister, this.openingCash);

  final int cashRegister;
  final String openingCash;

  Json toJson() => _$OpenShiftRequestToJson(this);
}

@JsonSerializable(createFactory: false, fieldRename: FieldRename.snake)
class ShiftHandoverRequest {
  const ShiftHandoverRequest(this.cashier, this.handoverCash);

  final int cashier;
  final String? handoverCash;

  Json toJson() => _$ShiftHandoverRequestToJson(this);
}

@JsonSerializable(createFactory: false)
class CloseShiftRequest {
  const CloseShiftRequest(this.actual, this.note);

  final Map<String, String> actual;
  final String note;

  Json toJson() => _$CloseShiftRequestToJson(this);
}

@JsonSerializable(createFactory: false, fieldRename: FieldRename.snake)
class CreateCustomerRequest {
  const CreateCustomerRequest(this.fullName, this.phone);

  final String fullName;
  final String phone;

  Json toJson() => _$CreateCustomerRequestToJson(this);
}

@JsonSerializable(createFactory: false, fieldRename: FieldRename.snake)
class InventoryCountRequest {
  const InventoryCountRequest(this.id, this.actualQuantity);

  final int id;
  final String? actualQuantity;

  Json toJson() => _$InventoryCountRequestToJson(this);
}

@JsonSerializable(createToJson: false)
class LocalReadiness {
  const LocalReadiness({required this.app, required this.ready});

  final String app;
  final bool ready;

  factory LocalReadiness.fromJson(Json json) => _$LocalReadinessFromJson(json);
}
