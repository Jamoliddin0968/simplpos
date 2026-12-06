import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/dialogs/shift_reports.dart';

class _ReportApi extends PosApi {
  _ReportApi() : super('https://example.com');

  bool offlineActive = true;

  @override
  Future<Json> shiftReport(int shiftId) async => {
    'offline_active': offlineActive,
    'offline_synced_count': 2,
    'by_method': [
      {
        'payment_method_id': 1,
        'payment_method': 'Karta',
        'payment_method_type': 'card',
        'expected': '30000.00',
      },
    ],
  };
}

class _Cashier extends Cashier {
  _Cashier(super.prefs, this.api);

  @override
  final _ReportApi api;
}

void main() {
  testWidgets(
    'Android shift close waits for offline sync and reconciles terminal totals',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final api = _ReportApi();
      addTearDown(api.close);
      final cashier = _Cashier(await SharedPreferences.getInstance(), api)
        ..shift = {'id': 10};
      addTearDown(cashier.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => shiftReport(context, cashier, close: true),
                child: const Text('Smenani tekshirish'),
              ),
            ),
          ),
        ),
      );
      final open = find.text('Smenani tekshirish');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Oflayn smena faol'), findsOneWidget);
      expect(find.text('Smenani yopish'), findsNothing);
      await tester.tap(find.text('Tushunarli'));
      await tester.pumpAndSettle();

      api.offlineActive = false;
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Sinxronlangan oflayn savdolar'), findsOneWidget);
      expect(find.text('30 000 so‘m'), findsOneWidget);
      expect(find.text('Haqiqiy terminal summasi'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '29 500,50');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('−499.50 so‘m'));
      expect(find.text('−499.50 so‘m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
