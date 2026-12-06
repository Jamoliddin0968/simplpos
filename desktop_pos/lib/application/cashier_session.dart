import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/core/deployment.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';

class Cashier extends ChangeNotifier {
  Cashier(this.prefs, {PosApi Function(String)? apiFactory})
    : createApi = apiFactory ?? PosApi.new;

  final SharedPreferences prefs;
  final PosApi Function(String) createApi;
  PosApi? _api;
  PosApi get api => _api!;
  Json? user;
  Json? register;
  Json? shift;
  Json store = {};
  List<Json> registers = [];
  List<Json> methods = [];
  bool loading = false;
  bool _disposed = false;
  int _session = 0;

  String get server => localServiceBuild
      ? localApiUrl
      : prefs.getString('api_url') ??
            const String.fromEnvironment(
              'SIMPLPOS_API_URL',
              defaultValue: localApiUrl,
            );
  bool can(String code) =>
      user?['is_superuser'] == true ||
      (user?['permissions'] as List?)?.contains(code) == true;
  bool get canUseRegister => can('sale.create') && can('shift.open');

  bool get canManageStore => const [
    'report.sales',
    'report.profit',
    'report.cashier',
    'sale.view_all',
    'product.view',
    'product.manage',
    'purchase.create',
    'supplier.payment',
    'supplier.return',
    'settings.manage',
    'user.manage',
    'role.manage',
    'audit.view',
    'cashbox.manage',
    'cash.operation',
    'expense.create',
    'expense.manage',
    'inventory.manage',
    'write_off.create',
    'customer.manage',
    'customer.payment',
    'report.stock',
  ].any(can);

  int get shiftId => shift?['id'] as int? ?? 0;
  bool get active =>
      shift != null && map(shift?['active_cashier'])['id'] == user?['id'];
  String get _registerKey => 'register:${api.shopScope}:${user?['id']}';

  Future<void> configure(String url) async {
    final normalized = PosApi.parseBase(url).toString();
    await prefs.setString('api_url', normalized);
    _notify();
  }

  Future<void> signIn(
    String username,
    String password, {
    bool allowManagement = false,
  }) async {
    final generation = ++_session;
    _api?.close();
    _api = createApi(server);
    final client = api;
    try {
      final who = await client.login(username, password);
      if (_session != generation) return;
      user = who;
      if (!canUseRegister && !(allowManagement && canManageStore)) {
        throw const PosError('Ushbu hisob uchun kassa ruxsati yo‘q.');
      }
      if (canUseRegister) {
        await setup();
      } else {
        _notify();
      }
    } catch (_) {
      if (_session == generation) signOut();
      rethrow;
    }
  }

  Future<void> setup() async {
    final generation = _session;
    loading = true;
    _notify();
    try {
      final client = api;
      final result = await Future.wait([
        client.list('cash-registers/'),
        client.list('payment-methods/'),
        client.get('settings/'),
      ]);
      if (generation != _session) return;
      registers = rows(result[0]).where((r) => r['is_active'] == true).toList();
      methods = rows(result[1]).where((r) => r['is_active'] == true).toList();
      store = map(result[2]);
      final saved = prefs.getInt(_registerKey);
      if (registers.any((r) => r['id'] == saved)) {
        await choose(registers.firstWhere((r) => r['id'] == saved));
      } else if (registers.length == 1) {
        await choose(registers.single);
      }
    } finally {
      if (generation == _session) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> choose(Json? next) async {
    final generation = _session;
    if (next == null) {
      register = shift = null;
      await prefs.remove(_registerKey);
    } else {
      final current = await api.get('shifts/current/', {
        'cash_register': next['id'],
      });
      if (generation != _session) return;
      register = next;
      shift = current == null ? null : map(current);
      await prefs.setInt(_registerKey, next['id'] as int);
    }
    _notify();
  }

  Future<void> openShift(String opening) async {
    final generation = _session;
    final current = await api.openShift(register!['id'] as int, opening);
    if (generation != _session) return;
    shift = current;
    _notify();
  }

  Future<void> takeShift(String amount) async {
    final generation = _session;
    final current = await api.takeShift(
      shiftId,
      user!['id'] as int,
      amount.isEmpty ? null : amount,
    );
    if (generation != _session) return;
    shift = current;
    _notify();
  }

  void shiftClosed() {
    shift = null;
    _notify();
  }

  void signOut() {
    _session++;
    _api?.close();
    _api = null;
    user = register = shift = null;
    store = {};
    registers = methods = [];
    loading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _api?.close();
    super.dispose();
  }
}
