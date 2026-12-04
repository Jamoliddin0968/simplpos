import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:simplpos_cashier/data/pos_api.dart';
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
