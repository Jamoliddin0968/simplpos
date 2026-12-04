import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:simplpos_cashier/core/deployment.dart';

Future<bool> isLocalServerReady(http.Client client) async {
  try {
    final response = await client
        .get(Uri.parse('$localServerOrigin/_simplpos/ready'))
        .timeout(const Duration(seconds: 2));
    if (response.statusCode != 200) return false;
    final payload = jsonDecode(response.body);
    return payload is Map &&
        payload['ready'] == true &&
        payload['app'] == 'simplpos-local';
  } on TimeoutException {
    return false;
  } on http.ClientException {
    return false;
  } on FormatException {
    return false;
  }
}
