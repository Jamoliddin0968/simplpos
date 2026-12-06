import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/dialogs/payment.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/checkout.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';

class FailingSaleApi extends PosApi {
  FailingSaleApi() : super('https://test.example/api/v1/');
  int? rejection;
  final List<Json> requests = [];
  @override
  Future<Json> quoteSale(Json sale) async => {'total': '11000'};
  @override
  Future<Json> sell(Json sale) async {
    requests.add(sale);
    if (rejection case final status?) {
      throw PosError('Rejected', status: status);
    }
    return {'id': 1};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'terminal draft survives checkout recreation and definitive rejection until explicitly reconciled',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = FailingSaleApi();
      var cart = Checkout(api, prefs, 2, 4);
      cart.add({'package_id': 11, 'product_name': 'Sut', 'quantity': '1'});
      cart.quote = {'total': '11000'};
      final payments = [
        {
          'payment_method_id': 2,
          'amount': '11000.00',
          'transaction_ref': 'BANK-1',
        },
      ];
      await cart.holdTerminal(payments, null);
      cart.dispose();
      cart = Checkout(api, prefs, 2, 4);
      expect(cart.lines.single.packageId, 11);
      expect(cart.total, 1100000);
      expect(cart.terminalPayment['confirmed'], false);
      await cart.holdTerminal(payments, null, confirmed: true);
      api.rejection = 400;
      await expectLater(cart.sell(payments, null), throwsA(isA<PosError>()));
      expect(cart.salePending, false);
      expect(cart.terminalPayment['confirmed'], true);
      await cart.cancelTerminal();
      expect(cart.pendingPayment, isEmpty);
      api.rejection = 503;
      await cart.holdTerminal(payments, null, confirmed: true);
      await expectLater(cart.sell(payments, null), throwsA(isA<PosError>()));
      expect(cart.salePending, true);
      await expectLater(cart.cancelTerminal(), throwsA(isA<PosError>()));
      final lastKey = api.requests.last['idempotency_key'];
      cart.dispose();
      cart = Checkout(api, prefs, 2, 4);
      api.rejection = null;
      await cart.sell(payments, null);
      expect(api.requests.last['idempotency_key'], lastKey);
      expect(cart.pendingPayment, isEmpty);
      expect(cart.lines, isEmpty);
      cart.dispose();
    },
  );
  testWidgets(
    'a removed terminal method blocks a replacement charge until reconciled',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = FailingSaleApi();
      final cart = Checkout(api, prefs, 2, 4);
      final cashier = Cashier(prefs);
      cashier.methods = [
        {'id': 1, 'name': 'Naqd', 'type': 'cash'},
      ];
      cart.add({'package_id': 11, 'product_name': 'Sut', 'quantity': '1'});
      cart.quote = {'total': '11000'};
      await cart.holdTerminal([
        {'payment_method_id': 2, 'amount': '11000.00'},
      ], null);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => takePayment(context, cashier, cart),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Saqlangan to‘lov usuli hozir faol emas. Menejer bilan tekshiring.',
        ),
        findsOneWidget,
      );
      final submit = tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Nasiya bilan yakunlash'),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(submit.onPressed, isNull);
      await tester.tap(find.text('Terminal to‘lovini bekor qilish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tekshirdim'));
      await tester.pumpAndSettle();
      expect(cart.pendingPayment, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      cart.dispose();
      cashier.dispose();
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );
}
