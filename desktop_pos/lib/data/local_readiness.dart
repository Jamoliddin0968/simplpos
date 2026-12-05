import 'dart:async';

import 'package:dio/dio.dart';

import 'package:simplpos_cashier/core/deployment.dart';
import 'package:simplpos_cashier/core/values.dart';

import 'api/payloads.dart';

Future<bool> isLocalServerReady(Dio client) async {
  const deadline = Duration(seconds: 2);
  try {
    final response = await client
        .get<Object?>(
          '$localServerOrigin/_simplpos/ready',
          options: Options(followRedirects: false),
        )
        .timeout(deadline);
    if (response.statusCode != 200 || response.data is! Json) return false;
    final payload = LocalReadiness.fromJson(response.data as Json);
    return payload.ready && payload.app == 'simplpos-local';
  } on TimeoutException {
    return false;
  } on DioException {
    return false;
  } on TypeError {
    return false;
  }
}
