import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/data/local_readiness.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/application/checkout.dart';

final preferencesProvider = Provider<SharedPreferences>((ref) {
  throw StateError('SharedPreferences must be initialized before startup.');
});

final apiFactoryProvider = Provider<PosApi Function(String)>(
  (ref) => PosApi.new,
);

final cashierProvider = ChangeNotifierProvider<Cashier>(
  (ref) => Cashier(
    ref.watch(preferencesProvider),
    apiFactory: ref.watch(apiFactoryProvider),
  ),
);

typedef CheckoutScope = ({PosApi api, int shiftId, int userId});

final checkoutProvider = ChangeNotifierProvider.autoDispose
    .family<Checkout, CheckoutScope>((ref, scope) {
      return Checkout(
        scope.api,
        ref.watch(preferencesProvider),
        scope.shiftId,
        scope.userId,
      );
    });

final localReadinessProvider = FutureProvider.autoDispose<bool>((ref) async {
  final client = Dio();
  ref.onDispose(() => client.close(force: true));
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  while (ref.mounted && DateTime.now().isBefore(deadline)) {
    if (await isLocalServerReady(client)) return true;
    if (ref.mounted) await Future<void>.delayed(const Duration(seconds: 1));
  }
  return false;
});
