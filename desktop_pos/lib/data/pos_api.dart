import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:simplpos_cashier/core/values.dart';

import 'api/payloads.dart';
import 'api/pos_rest_client.dart';

class PosApi {
  PosApi(String baseUrl, {HttpClientAdapter? adapter})
    : base = parseBase(baseUrl) {
    _dio = Dio(
      BaseOptions(
        baseUrl: base.toString(),
        connectTimeout: _deadline,
        sendTimeout: _deadline,
        receiveTimeout: _deadline,
        followRedirects: false,
        headers: {'Accept': 'application/json'},
        contentType: Headers.jsonContentType,
      ),
    );
    if (adapter != null) _dio.httpClientAdapter = adapter;
    _rest = PosRestClient(_dio);
  }

  static const _deadline = Duration(seconds: 15);
  static final _route = RegExp(r'^(?:[a-zA-Z0-9_-]+/)+$');

  final Uri base;
  late final Dio _dio;
  late final PosRestClient _rest;
  String? _access;
  String? _refresh;
  String? _shopCode;
  String? get shopCode => _shopCode;
  String get shopScope => _shopCode == null ? '$base' : '$base#$_shopCode';
  Future<Json> scanProduct(String code, Object? customerId) async =>
      map(await get('products/scan/', {'code': code, 'customer': customerId}));

  Future<Json> product(Object? id) async => map(await get('products/$id/'));

  Future<List<Json>> searchProducts(String search) async =>
      (await searchProductPage(search)).items;

  Future<({List<Json> items, bool hasNext})> searchProductPage(
    String search, {
    Object? category,
    int page = 1,
  }) async {
    final response = await get('products/', {
      'search': search,
      'is_active': true,
      'category': ?category,
      'page_size': 30,
      'page': page,
    });
    return (items: rows(response), hasNext: map(response)['next'] != null);
  }

  Future<List<Json>> searchCustomers(
    String search, {
    required bool debtors,
  }) async => rows(
    await get('customers/', {
      'search': search,
      'is_active': true,
      if (debtors) 'has_debt': true,
      'page_size': 30,
    }),
  );

  Future<Json> createCustomer(String name, String phone) => _jsonObject(
    (token) => _rest.createCustomer(token, CreateCustomerRequest(name, phone)),
  );

  Future<Json> cashOperation(
    int shiftId,
    String direction,
    int amount,
    String reason,
  ) => post('cash-operations/', {
    'shift': shiftId,
    'type': direction,
    'amount': decimal(amount),
    'reason': reason,
  });

  Future<Json> receiveDebt(
    Object? customerId,
    int shiftId,
    Object method,
    int amount,
    String note,
  ) => post('customers/$customerId/pay/', {
    'payment_method': method,
    'amount': decimal(amount),
    'shift': shiftId,
    'note': note,
  });

  Future<Json> findSale(String number) async => map(
    await get('sales/find/', {
      'number': number.startsWith('S-')
          ? number
          : 'S-${number.padLeft(6, '0')}',
    }),
  );

  Future<Json> returnSale(
    Object? saleId,
    int shiftId,
    List<Json> items,
    Object? method,
    String reason,
  ) => post('sales/$saleId/return/', {
    'shift_id': shiftId,
    'items': items,
    'refund_method_id': method,
    'reason': reason,
  });

  Future<List<Json>> shiftSales(int shiftId) async =>
      rows(await get('sales/', {'shift': shiftId, 'page_size': 100}));

  Future<Json> sale(int id) async => map(await get('sales/$id/'));

  Future<Json> shiftReport(int shiftId) async =>
      map(await get('shifts/$shiftId/report/'));

  Future<Json> closeShift(
    int shiftId,
    Map<String, String> actual,
    String note,
  ) => _jsonObject(
    (token) =>
        _rest.closeShift(token, shiftId, CloseShiftRequest(actual, note)),
  );

  Future<Json> openShift(int cashRegister, String openingCash) => _jsonObject(
    (token) =>
        _rest.openShift(token, OpenShiftRequest(cashRegister, openingCash)),
  );

  Future<Json> takeShift(int id, int cashier, String? amount) => _jsonObject(
    (token) =>
        _rest.takeShift(token, id, ShiftHandoverRequest(cashier, amount)),
  );

  Future<void> countInventory(
    int inventoryId,
    int itemId,
    String? quantity,
  ) async {
    await _authorized(
      (token) => _rest.countInventory(token, inventoryId, [
        InventoryCountRequest(itemId, quantity),
      ]),
    );
  }

  Future<Json> quoteSale(Json sale) =>
      _jsonObject((token) => _rest.quote(token, sale));

  Future<Json> sell(Json sale) =>
      _jsonObject((token) => _rest.sell(token, sale));

  Future<void>? _refreshing;
  bool _closed = false;

  static Uri parseBase(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !(uri.scheme == 'https' ||
            uri.scheme == 'http' &&
                {'localhost', '127.0.0.1', '::1'}.contains(uri.host))) {
      throw const PosError(
        'HTTPS API manzilini kiriting (lokal sinov uchun localhost).',
      );
    }
    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    return uri.replace(path: path.isEmpty ? '/api/v1/' : '$path/');
  }

  Future<Json> login(String username, String password) async {
    _shopCode = null;
    _dio.options.headers.remove('X-Shop');
    final result = await _call(
      () => _rest.login(LoginRequest(username, password)),
    );
    _access = result.access;
    _refresh = result.refresh;
    if (_access == null) {
      throw const PosError('Server kirish tokenini qaytarmadi.');
    }
    final user = result.user ?? <String, dynamic>{};
    final code = map(user['shop'])['code'];
    if (code is String && code.isNotEmpty) {
      _shopCode = code;
      _dio.options.headers['X-Shop'] = code;
    }
    return user;
  }

  Future<Object?> get(String path, [Map<String, Object?> query = const {}]) =>
      request('GET', path, query: query);

  Future<Json> post(String path, Json body) async =>
      map(await request('POST', path, body: body));

  Future<List<Json>> list(
    String path, [
    Map<String, Object?> query = const {},
  ]) async {
    final items = <Json>[];
    for (var page = 1; ; page++) {
      final value = await get(path, {...query, 'page_size': 500, 'page': page});
      items.addAll(rows(value));
      if (value is! Map || value['next'] == null) return items;
    }
  }

  Future<Object?> request(
    String method,
    String path, {
    Object? body,
    Map<String, Object?> query = const {},
  }) async {
    if (!_route.hasMatch(path)) {
      throw const PosError('API manzili noto‘g‘ri.');
    }
    final params = {
      for (final entry in query.entries)
        if (entry.value != null && entry.value != '')
          entry.key: '${entry.value}',
    };
    final result = await _authorized<Object?>(
      (token) => switch (method) {
        'GET' => _rest.get(token, path, params),
        'POST' => _rest.post(token, path, body),
        'PATCH' => _rest.patch(token, path, body),
        'DELETE' => _rest.delete(token, path),
        _ => throw ArgumentError.value(
          method,
          'method',
          'Unsupported HTTP method',
        ),
      },
    );
    return _readJson(result);
  }

  Future<Json> _jsonObject(Future<String?> Function(String?) call) async =>
      map(_readJson(await _authorized(call)));

  Future<T> _authorized<T>(Future<T> Function(String?) operation) async {
    final access = _access;
    try {
      return await _call(
        () => operation(access == null ? null : 'Bearer $access'),
      );
    } on PosError catch (error) {
      if (error.status != 401 || _refresh == null || _closed) rethrow;
      if (_access == access) {
        await (_refreshing ??= _renew(
          _refresh!,
        ).whenComplete(() => _refreshing = null));
      }
      final renewed = _access;
      return _call(() => operation(renewed == null ? null : 'Bearer $renewed'));
    }
  }

  Future<void> _renew(String refresh) async {
    final result = await _call(() => _rest.refresh(RefreshRequest(refresh)));
    _access = result.access;
    _refresh = result.refresh ?? refresh;
    if (_access == null) {
      throw const PosError('Sessiya tugadi. Qayta kiring.', status: 401);
    }
  }

  Future<T> _call<T>(Future<T> Function() operation) async {
    if (_closed) throw const PosError('Sessiya tugadi.', status: 401);
    try {
      return await operation().timeout(_deadline);
    } on TimeoutException {
      throw const PosError('Server javob bermadi. Qayta urinib ko‘ring.');
    } on FormatException {
      throw const PosError('Server javobi noto‘g‘ri.');
    } on TypeError {
      throw const PosError('Server javobi noto‘g‘ri.');
    } on DioException catch (error) {
      final response = error.response;
      final status = response?.statusCode;
      if (status != null && (status < 200 || status >= 300)) {
        final body = response?.data;
        final message = body is String
            ? _errorText(body)
            : _messages(body).join('\n').trim();
        throw PosError(
          status >= 500
              ? 'Server xatosi ($status).'
              : message.isEmpty
              ? 'Xatolik ($status).'
              : message,
          status: status,
        );
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          throw const PosError('Server javob bermadi. Qayta urinib ko‘ring.');
        case DioExceptionType.cancel when _closed:
          throw const PosError('Sessiya tugadi.', status: 401);
        default:
          if (error.error is FormatException) {
            throw const PosError('Server javobi noto‘g‘ri.');
          }
          throw const PosError('Server bilan aloqa yo‘q.');
      }
    }
  }

  Object? _readJson(Object? body) {
    if (body is! String) return body;
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const PosError('Server javobi noto‘g‘ri.');
    }
  }

  String _errorText(String body) {
    try {
      return _messages(jsonDecode(body)).join('\n').trim();
    } on FormatException {
      return '';
    }
  }

  Iterable<String> _messages(Object? value) sync* {
    if (value is String) {
      yield value;
    } else if (value is List) {
      for (final element in value) {
        yield* _messages(element);
      }
    } else if (value is Map) {
      for (final element in value.values) {
        yield* _messages(element);
      }
    }
  }

  void close() {
    _closed = true;
    _access = _refresh = null;
    _dio.close(force: true);
  }
}
