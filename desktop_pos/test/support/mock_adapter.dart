import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

ResponseBody jsonResponse(Object? value, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(value),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=UTF-8'],
      },
    );

class MockAdapter implements HttpClientAdapter {
  const MockAdapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions, String body) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = requestStream == null
        ? ''
        : await utf8.decoder.bind(requestStream).join();
    return respond(options, body);
  }

  @override
  void close({bool force = false}) {}
}
