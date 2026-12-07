import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_stock.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'stock balances retry, filters, pagination and product movements',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final queries = <Uri>[];
      var fail = true;
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, _) async {
          queries.add(request.uri);
          if (request.path == 'auth/login/') {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['product.view', 'report.stock'],
              },
            });
          }
          if (request.path == 'reports/stock-balances/') {
            if (fail) {
              fail = false;
              return jsonResponse({'detail': 'Unavailable'}, 503);
            }
            return jsonResponse({
              'next': request.queryParameters['page'] == '1' ? 'next' : null,
              'summary': {
                'products': 40,
                'retail_value': '22000',
                'cost_value': null,
              },
              'results': [
                {
                  'id': 4,
                  'name': 'Sut',
                  'unit': 'dona',
                  'stock_quantity': '2',
                  'retail_price': '11000',
                  'retail_value': '22000',
                  'is_low': true,
                  'min_stock': 5,
                },
              ],
            });
          }
          if (request.path == 'stock-movements/') {
            return jsonResponse({
              'next': null,
              'results': [
                {
                  'id': 1,
                  'product': 4,
                  'product_name': 'Sut',
                  'type_display': 'Sotuv',
                  'status_display': 'Bajarildi',
                  'quantity': '-1',
                  'balance_after': '2',
                  'created_at': '2026-12-06T08:00:00Z',
                },
              ],
            });
          }
          throw StateError('Unexpected ${request.uri}');
        }),
      );
      final session = Cashier(
        await SharedPreferences.getInstance(),
        apiFactory: (_) => api,
      );
      await tester.runAsync(
        () => session.signIn('owner', 'password', allowManagement: true),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(MaterialApp(home: MobileStock(session: session)));
      await tester.pumpAndSettle();
      expect(find.text('Qayta urinish'), findsOneWidget);
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(find.text('Sut'), findsOneWidget);
      expect(find.text('Tannarxda'), findsNothing);
      await tester.tap(find.text('Keyingi'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['page'], '2');
      await tester.tap(find.textContaining('Filtrlar ·'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kam qolganlar'));
      await tester.tap(find.text('Qo‘llash'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['low'], '1');
      expect(queries.last.queryParameters['page'], '1');
      await tester.tap(find.text('Sut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tovar harakatlari'));
      await tester.pumpAndSettle();
      expect(queries.last.path, '/api/v1/stock-movements/');
      expect(queries.last.queryParameters['product'], '4');
      expect(find.text('Sut'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('batch filters and details hide cost without permission', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final queries = <Uri>[];
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, _) async {
        queries.add(request.uri);
        if (request.path == 'auth/login/') {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['report.stock'],
            },
          });
        }
        if (request.path == 'batches/') {
          return jsonResponse({
            'results': [
              {
                'id': 1,
                'product': 4,
                'product_name': 'Sut',
                'batch_number': 'P-1',
                'remaining_quantity': '3',
                'initial_quantity': '5',
                'cost_price': '8000',
                'expiry_date': '2026-12-08',
              },
            ],
            'next': null,
          });
        }
        throw StateError('Unexpected ${request.uri}');
      }),
    );
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MobileStock(session: session, view: MobileStockView.batches),
      ),
    );
    await tester.pumpAndSettle();
    expect(queries.last.queryParameters['available'], 'true');
    await tester.tap(find.text('Sut'));
    await tester.pumpAndSettle();
    expect(find.text('P-1'), findsOneWidget);
    expect(find.text('Tannarx'), findsNothing);
    expect(find.text('Tovar harakatlari'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stock permissions prevent protected API calls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter(
        (_, _) async => throw StateError('Must not request'),
      ),
    );
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MobileStock(session: session, view: MobileStockView.batches),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bu bo‘lim uchun ruxsat yo‘q.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
