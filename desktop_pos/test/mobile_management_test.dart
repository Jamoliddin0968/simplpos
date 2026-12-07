import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/store_management.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'mobile management navigation keeps permissions, filters and retry',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final queries = <Uri>[];
      var failed = false;
      final client = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, _) async {
          queries.add(request.uri);
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'username': 'owner',
                'permissions': [
                  'report.sales',
                  'product.view',
                  'sale.create',
                  'sale.view_all',
                  'customer.manage',
                  'report.cashier',
                ],
              },
            });
          }
          if (request.uri.path.endsWith('reports/dashboard/')) {
            return jsonResponse({
              'today': {'total': '54000', 'count': 2},
              'low_stock_count': 1,
              'overdue_count': 2,
              'open_shifts': [
                {'id': 9},
              ],
            });
          }
          if (request.uri.path.endsWith('products/')) {
            if (!failed) {
              failed = true;
              return jsonResponse({'detail': 'Connection interrupted'}, 503);
            }
            return jsonResponse({
              'results': [
                {
                  'id': 1,
                  'name': 'Sut',
                  'stock_quantity': '2',
                  'retail_price': '11000',
                  'unit_name': 'dona',
                },
              ],
            });
          }
          if (request.uri.path.endsWith('customers/')) {
            return jsonResponse({'results': []});
          }
          throw StateError('Unexpected request ${request.uri}');
        }),
      );
      final session = Cashier(
        await SharedPreferences.getInstance(),
        apiFactory: (_) => client,
      );
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StoreManagement(session: session, onSignOut: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationDestination), findsNWidgets(5));
      expect(find.text('54 000 so‘m'), findsOneWidget);

      await tester.tap(find.text('Qoldig‘i kam tovarlar'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['low_stock'], 'true');
      expect(find.text('Server xatosi (503).'), findsOneWidget);
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(find.text('Sut'), findsOneWidget);
      expect(queries.last.queryParameters['low_stock'], 'true');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Mijozlar'),
        ),
      );
      await tester.pumpAndSettle();
      expect(queries.last.path, '/api/v1/customers/');
      expect(queries.last.queryParameters.containsKey('has_debt'), isFalse);
      await tester.tap(find.text('Qarzdorlar'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['has_debt'], 'true');
      await tester.tap(find.text('Barchasi'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters.containsKey('has_debt'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stock viewer cannot reach sales or customer tabs', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, _) async {
        expect(request.uri.path, '/api/v1/auth/login/');
        return jsonResponse({
          'access': 'token',
          'user': {
            'id': 1,
            'permissions': ['product.view', 'product.manage'],
          },
        });
      }),
    );
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => client,
    );
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StoreManagement(session: session, onSignOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('Sotuvlar'), findsNothing);
    expect(find.text('Mijozlar'), findsNothing);
    expect(find.text('Tovarlar va qoldiq'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
