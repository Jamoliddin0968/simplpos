import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_customer_sales.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'customer sales keeps scope through retry, paging, filters and detail',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final requests = <Uri>[];
      var failure = true;
      final sale = {
        'id': 12,
        'number': 'S-000012',
        'status': 'completed',
        'total_amount': '24000',
        'paid_amount': '20000',
        'debt_remaining': '4000',
        'debt_due_date': '2026-12-12',
        'items_discount': '1000',
        'created_at': '2026-12-07T10:00:00Z',
        'cashier_name': 'Admin',
      };
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, _) async {
          requests.add(request.uri);
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['report.sales', 'sale.create'],
              },
            });
          }
          if (request.uri.path == '/api/v1/sales/') {
            expect(request.uri.queryParameters['customer'], '4');
            if (failure) {
              failure = false;
              return jsonResponse({'detail': 'Server unavailable'}, 503);
            }
            final empty = request.uri.queryParameters['page'] == '2';
            return jsonResponse({
              'results': empty ? [] : [sale],
              'next': empty ? null : 'next',
            });
          }
          if (request.uri.path == '/api/v1/sales/12/') {
            return jsonResponse({...sale, 'items': [], 'payments': []});
          }
          throw StateError('Unexpected route: ${request.uri.path}');
        }),
      );
      final session = Cashier(prefs, apiFactory: (_) => api);
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCustomerSales(
            session: session,
            customerId: 4,
            customerName: 'Aliyev Vali',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(
        find.text('Siz rasmiylashtirgan sotuvlar ko‘rsatiladi.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Keyingi'));
      await tester.pumpAndSettle();
      expect(find.text('Xaridlar yo‘q.'), findsOneWidget);
      expect(requests.last.queryParameters['page'], '2');
      await tester.enterText(find.byType(TextField), 'S-000012');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['page'], '1');
      expect(requests.last.queryParameters['search'], 'S-000012');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Filtrlar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qarzi bor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qo‘llash'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['has_debt'], 'true');
      expect(requests.last.queryParameters['customer'], '4');
      await tester.tap(find.text('S-000012 · 24 000 so‘m'));
      await tester.pumpAndSettle();
      expect(find.text('Sotuv tafsilotlari'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(requests.last.path, '/api/v1/sales/');
      expect(requests.last.queryParameters['has_debt'], 'true');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('customer sales denies access before an API request', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final session = Cashier(prefs);
    addTearDown(session.dispose);
    session.user = {
      'permissions': ['customer.payment'],
    };
    await tester.pumpWidget(
      MaterialApp(home: MobileCustomerSales(session: session, customerId: 4)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bu bo‘lim uchun ruxsat yo‘q.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
