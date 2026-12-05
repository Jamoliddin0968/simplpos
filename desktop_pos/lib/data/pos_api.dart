import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:simplpos_cashier/core/values.dart';

class PosApi {
  PosApi(String baseUrl, {http.Client? client})
    : base = parseBase(baseUrl),
      _client = client ?? http.Client();

  final Uri base;
  final http.Client _client;
  String? _access;
  String? _refresh;
  Future<Json> scanProduct(String code, Object? customerId) async =>
      map(await get('products/scan/', {'code': code, 'customer': customerId}));

  Future<Json> product(Object? id) async => map(await get('products/$id/'));

  Future<List<Json>> searchProducts(String search) async => rows(
    await get('products/', {
      'search': search,
      'is_active': true,
      'page_size': 30,
    }),
  );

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

  Future<Json> createCustomer(String name, String phone) =>
      post('customers/', {'full_name': name, 'phone': phone});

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
  ) => post('shifts/$shiftId/close/', {'actual': actual, 'note': note});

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
    final result = map(
      await _send(
        'POST',
        'auth/login/',
        body: {'username': username, 'password': password},
        signedIn: false,
      ),
    );
    _access = result['access'] as String?;
    _refresh = result['refresh'] as String?;
    if (_access == null) {
      throw const PosError('Server kirish tokenini qaytarmadi.');
    }
    return map(result['user']);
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
    final token = _access;
    try {
      return await _send(method, path, body: body, query: query);
    } on PosError catch (error) {
      if (error.status != 401 || _refresh == null || _closed) rethrow;
      if (_access == token) {
        await (_refreshing ??= _renew().whenComplete(() => _refreshing = null));
      }
      return _send(method, path, body: body, query: query);
    }
  }

  Future<void> _renew() async {
    final result = map(
      await _send(
        'POST',
        'auth/refresh/',
        body: {'refresh': _refresh},
        signedIn: false,
      ),
    );
    _access = result['access'] as String?;
    _refresh = (result['refresh'] as String?) ?? _refresh;
    if (_access == null) {
      throw const PosError('Sessiya tugadi. Qayta kiring.', status: 401);
    }
  }

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Map<String, Object?> query = const {},
    bool signedIn = true,
  }) async {
    if (_closed) throw const PosError('Sessiya tugadi.', status: 401);
    final target = base.resolve(path);
    if (!target.path.startsWith(base.path) || target.origin != base.origin) {
      throw const PosError('API manzili noto‘g‘ri.');
    }
    final uri = target.replace(
      queryParameters: query.isEmpty
          ? null
          : {
              for (final entry in query.entries)
                if (entry.value != null && entry.value != '')
                  entry.key: '${entry.value}',
            },
    );
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (signedIn && _access != null) {
      request.headers['Authorization'] = 'Bearer $_access';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const PosError('Server javob bermadi. Qayta urinib ko‘ring.');
    } on http.ClientException {
      throw const PosError('Server bilan aloqa yo‘q.');
    }
    Object? data;
    try {
      if (response.bodyBytes.isNotEmpty) {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      }
    } on FormatException {
      if (response.statusCode < 400) {
        throw const PosError('Server javobi noto‘g‘ri.');
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final status = response.statusCode;
      throw PosError(
        status >= 500
            ? 'Server xatosi ($status).'
            : (_messages(data).join('\n').trim().isEmpty
                  ? 'Xatolik ($status).'
                  : _messages(data).join('\n')),
        status: status,
      );
    }
    return data;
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
    _client.close();
  }
}
