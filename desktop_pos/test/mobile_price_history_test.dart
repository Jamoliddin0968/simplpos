import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_product_price_history.dart';

class _HistoryApi extends PosApi {
  _HistoryApi() : super('https://example.com');
  final pages = <Object?>[];

  @override
  Future<Object?> get(
    String path, [
    Map<String, Object?> query = const {},
  ]) async {
    expect(path, 'products/7/price_history/');
    pages.add(query['page']);
    if (pages.length == 1) throw const PosError('Server band.', status: 503);
    return {
      'next': query['page'] == 1 ? 'next' : null,
      'results': query['page'] == 1
          ? [
              {
                'package_name': 'dona',
                'price_type_name': 'Chakana',
                'old_price': null,
                'new_price': '11000.00',
                'min_quantity': '1.000',
                'created_at': '2026-12-06T08:00:00Z',
                'changed_by_name': 'Admin',
              },
            ]
          : [],
    };
  }
}

class _HistorySession extends Cashier {
  _HistorySession(super.prefs, this.client, {this.allowed = true});
  final _HistoryApi client;
  final bool allowed;
  @override
  PosApi get api => client;
  @override
  bool can(String code) => code == 'product.view' && allowed;
}

void main() {
  testWidgets(
    'price history is read only with retry, pagination and product view permission',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _HistoryApi();
      addTearDown(api.close);
      final session = _HistorySession(prefs, api);
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MobileProductPriceHistory(
            session: session,
            productId: 7,
            productName: 'Sut',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Server band.'), findsOneWidget);
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(find.text('— → 11 000 so‘m'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      await tester.tap(find.text('Keyingi'));
      await tester.pumpAndSettle();
      expect(find.text('Narxlar tarixi yo‘q'), findsOneWidget);
      expect(api.pages, [1, 1, 2]);
      final denied = _HistorySession(prefs, api, allowed: false);
      addTearDown(denied.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MobileProductPriceHistory(
            key: const ValueKey('denied'),
            session: denied,
            productId: 7,
            productName: 'Sut',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tovarni ko‘rishga ruxsat yo‘q.'), findsOneWidget);
      expect(api.pages, [1, 1, 2]);
      expect(tester.takeException(), isNull);
    },
  );
}
