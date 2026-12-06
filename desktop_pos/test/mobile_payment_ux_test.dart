import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/application/checkout.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/dialogs/payment.dart';

class _CashApi extends PosApi {
  _CashApi() : super('https://example.com');
  final List<Json> sales = [];

  @override
  Future<Json> quoteSale(Json sale) async => {'total': '11000'};

  @override
  Future<Json> sell(Json sale) async {
    sales.add(sale);
    return {'id': 1};
  }
}

void main() {
  testWidgets(
    'mobile cash choice shows change, validates short payment and submits selected method',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _CashApi();
      final cart = Checkout(api, prefs, 2, 4);
      final cashier = Cashier(prefs);
      cashier.methods = [
        {'id': 1, 'name': 'Naqd', 'type': 'cash'},
        {'id': 2, 'name': 'Karta', 'type': 'card'},
      ];
      cart.add({'package_id': 11, 'product_name': 'Sut', 'quantity': '1'});
      cart.quote = {'total': '11000'};
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () => takePayment(context, cashier, cart),
                  child: const Text('Open'),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Naqd'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.enterText(find.byType(TextField), '10000');
      await tester.pumpAndSettle();
      final finish = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Nasiya bilan yakunlash'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(finish.onPressed, isNull);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField), '50000');
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('39 000 so‘m'), findsOneWidget);
      await tester.tap(find.text('Yakunlash'));
      await tester.pumpAndSettle();
      expect(api.sales.single['payments'], [
        {
          'payment_method_id': 1,
          'amount': '11000.00',
          'received_amount': '50000.00',
        },
      ]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      cart.dispose();
      cashier.dispose();
      api.close();
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );
}
