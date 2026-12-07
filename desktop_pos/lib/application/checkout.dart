import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/domain/cart_line.dart';

class Checkout extends ChangeNotifier {
  Checkout(this.api, this.prefs, this.shiftId, int userId)
    : key = _cartKey(api, shiftId, userId) {
    try {
      final data = map(jsonDecode(prefs.getString(key) ?? '{}'));
      lines.addAll(rows(data['lines']).map(CartLine.new));
      customer = data['customer'] == null ? null : map(data['customer']);
      receiptDiscount = minor(data['discount']);
    } on FormatException {
      unawaited(prefs.remove(key));
    }
    if (lines.isNotEmpty) refresh();
  }

  static String _cartKey(PosApi api, int shiftId, int userId) =>
      'cart:${api.shopScope}:$shiftId:$userId';

  static bool hasPendingFor(
    PosApi api,
    SharedPreferences prefs,
    int shiftId,
    int userId,
  ) {
    final key = _cartKey(api, shiftId, userId);
    return prefs.containsKey('terminal:$key') ||
        prefs.containsKey('checkout:$key');
  }

  final PosApi api;
  final SharedPreferences prefs;
  final int shiftId;
  final String key;
  final List<CartLine> lines = [];
  Json? customer;
  Json? approver;
  Json? quote;
  String? error;
  bool quoting = false;
  bool saving = false;
  int receiptDiscount = 0;
  Timer? _timer;
  int _revision = 0;
  bool _disposed = false;
  String? _attemptKey;
  String? _attemptSignature;
  String get _pendingKey => 'checkout:$key';
  String get _terminalKey => 'terminal:$key';
  bool get salePending => prefs.getStringList(_pendingKey) != null;

  Json get terminalPayment {
    try {
      return map(jsonDecode(prefs.getString(_terminalKey) ?? '{}'));
    } on FormatException {
      return {};
    }
  }

  Json get pendingPayment {
    final saved = prefs.getStringList(_pendingKey);
    if (saved == null || saved.length != 3) return terminalPayment;
    try {
      return map(jsonDecode(saved[2]));
    } on FormatException {
      return {};
    }
  }

  Future<void> holdTerminal(
    List<Json> payments,
    String? dueDate, {
    bool confirmed = false,
  }) async {
    if (salePending) {
      throw const PosError('Avval yuborilgan sotuvni tekshiring.');
    }
    final storedCart = await prefs.setString(
      key,
      jsonEncode({
        'lines': lines.map((line) => line.saved).toList(),
        'customer': customer,
        'discount': decimal(receiptDiscount),
      }),
    );
    if (!storedCart ||
        !await prefs.setString(
          _terminalKey,
          jsonEncode({
            'payments': payments,
            'due': dueDate,
            'confirmed': confirmed,
            'total': decimal(total),
          }),
        )) {
      throw const PosError('Terminal to‘lovini qurilmaga saqlab bo‘lmadi.');
    }
    notifyListeners();
  }

  Future<void> cancelTerminal() async {
    if (salePending) {
      throw const PosError('Avval yuborilgan sotuvni tekshiring.');
    }
    if (!await prefs.remove(_terminalKey)) {
      throw const PosError('Terminal holatini saqlab bo‘lmadi.');
    }
    notifyListeners();
  }

  bool get needsApproval =>
      error?.startsWith('Chegirma limitdan oshdi') == true;
  int get total => minor(terminalPayment['total'] ?? quote?['total']);

  Json get payload => {
    'items': lines.map((line) => line.payload).toList(),
    'customer_id': customer?['id'],
    'receipt_discount': decimal(receiptDiscount),
    ...?approver,
  };

  void add(Json item) {
    final line = CartLine(item);
    final index = lines.indexWhere(
      (existing) =>
          !line.weighted &&
          !existing.weighted &&
          existing.packageId == line.packageId,
    );
    if (index < 0) {
      lines.add(line);
    } else {
      final existing = lines[index];
      existing.count = ((existing.count + line.count) * 1000).round() / 1000;
    }
    changed();
  }

  void clear() {
    lines.clear();
    customer = approver = null;
    receiptDiscount = 0;
    changed();
  }

  void changed() {
    if (lines.isEmpty && customer == null && receiptDiscount == 0) {
      unawaited(prefs.remove(key));
    } else {
      unawaited(
        prefs.setString(
          key,
          jsonEncode({
            'lines': lines.map((line) => line.saved).toList(),
            'customer': customer,
            'discount': decimal(receiptDiscount),
          }),
        ),
      );
    }
    refresh();
  }

  void refresh() {
    if (_disposed) return;
    final revision = ++_revision;
    _timer?.cancel();
    quoting = lines.isNotEmpty;
    error = null;
    if (!quoting) quote = null;
    notifyListeners();
    if (!quoting) return;
    _timer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final result = await api.quoteSale({...payload, 'shift_id': shiftId});
        if (_disposed || revision != _revision) return;
        quote = result;
        error = null;
      } on PosError catch (e) {
        if (_disposed || revision != _revision) return;
        quote = null;
        error = e.message;
        if (e.message.contains('Tasdiqlovchi login yoki PIN')) approver = null;
      } finally {
        if (!_disposed && revision == _revision) {
          quoting = false;
          notifyListeners();
        }
      }
    });
  }

  Future<Json> sell(List<Json> payments, String? dueDate) async {
    if (saving) throw const PosError('Sotuv yuborilmoqda.');
    final body = {
      ...payload,
      'shift_id': shiftId,
      'payments': payments,
      'debt_due_date': ?dueDate,
    };
    // Kassir ko'rgan summa (server farq bo'lsa `total_changed` qaytaradi). Imzoga kirmaydi:
    // noma'lum natijali sotuvni qayta yuborishda quote yangilangan bo'lsa ham o'sha sotuv yuboriladi.
    final expectedTotal = terminalPayment['total'] ?? quote?['total'];
    final signature = sha256
        .convert(utf8.encode(jsonEncode({...body}..remove('approver_pin'))))
        .toString();
    final persisted = prefs.getStringList(_pendingKey);
    if (_attemptKey == null && (persisted?.length ?? 0) >= 2) {
      _attemptKey = persisted![0];
      _attemptSignature = persisted[1];
    }
    if (_attemptSignature != null && _attemptSignature != signature) {
      throw const PosError(
        'Oldingi sotuv natijasi noma’lum. Avval o‘sha ma’lumotlar bilan qayta yuboring.',
      );
    }
    _attemptKey ??= checkoutKey();
    _attemptSignature = signature;
    saving = true;
    try {
      final stored = await prefs.setStringList(_pendingKey, [
        _attemptKey!,
        signature,
        jsonEncode({'payments': payments, 'due': dueDate}),
      ]);
      if (!stored) throw const PosError('Sotuvni qurilmaga saqlab bo‘lmadi.');
      final sale = await api.sell({
        ...body,
        'expected_total': ?expectedTotal,
        'idempotency_key': _attemptKey,
      });
      _attemptKey = _attemptSignature = null;
      await prefs.remove(_terminalKey);
      clear();
      await prefs.remove(_pendingKey);
      return sale;
    } on PosError catch (error) {
      if ({400, 403, 404, 422}.contains(error.status)) {
        _attemptKey = _attemptSignature = null;
        await prefs.remove(_pendingKey);
        if (error.message.startsWith('Chek summasi o')) refresh();
      }
      rethrow;
    } finally {
      saving = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _disposed = true;
    super.dispose();
  }
}
