import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_management_filters.dart';

import 'support/mock_adapter.dart';

void main() {
  Future<Cashier> login(WidgetTester tester, MockAdapter adapter) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final api = PosApi('https://example.com', adapter: adapter);
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    return session;
  }

  testWidgets('sales filters keep dates and avoid forbidden lookups', (
    tester,
  ) async {
    var requests = 0;
    Json? result;
    final session = await login(
      tester,
      MockAdapter((request, _) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['report.sales'],
            },
          });
        }
        requests++;
        return jsonResponse([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showMobileManagementFilters(
                  context,
                  session,
                  MobileManagementFilterKind.sales,
                  filters: {
                    'date_from': '2026-12-01',
                    'date_to': '2026-12-07',
                    'has_debt': true,
                  },
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Smena ID'), '9');
    await tester.enterText(find.widgetWithText(TextFormField, 'Mijoz ID'), '7');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Kassir ID'),
      '3',
    );
    await tester.tap(find.text('Qo‘llash'));
    await tester.pumpAndSettle();
    expect(result, {
      'date_from': '2026-12-01',
      'date_to': '2026-12-07',
      'has_debt': true,
      'shift': '9',
      'customer': '7',
      'cashier': '3',
    });
    expect(requests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase supplier filter retries and selects page two', (
    tester,
  ) async {
    final queries = <Uri>[];
    Json? result;
    var failed = false;
    final session = await login(
      tester,
      MockAdapter((request, _) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['purchase.create'],
            },
          });
        }
        queries.add(request.uri);
        if (!failed) {
          failed = true;
          return jsonResponse({'detail': 'Try again'}, 503);
        }
        final page = request.uri.queryParameters['page'];
        return jsonResponse({
          'next': page == '1' ? 'next' : null,
          'results': [
            {
              'id': page == '1' ? 1 : 2,
              'name': page == '1' ? 'First supplier' : 'Second supplier',
            },
          ],
        });
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showMobileManagementFilters(
                  context,
                  session,
                  MobileManagementFilterKind.purchases,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ta’minotchi · Barchasi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keyingi'));
    await tester.pumpAndSettle();
    expect(queries.last.queryParameters['page'], '2');
    await tester.tap(find.text('Second supplier'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qo‘llash'));
    await tester.pumpAndSettle();
    expect(result, {'supplier': 2});
    expect(tester.takeException(), isNull);
  });
}
