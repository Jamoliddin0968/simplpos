import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/store_management.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets('audit-only owner can filter and read an audit entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final requests = <Uri>[];
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, _) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 3,
              'permissions': ['audit.view'],
            },
          });
        }
        if (!request.uri.path.endsWith('audit-logs/')) {
          throw StateError('Unexpected request: ${request.uri.path}');
        }
        requests.add(request.uri);
        return jsonResponse({
          'results': [
            {
              'id': 1,
              'action': 'update',
              'entity_type': 'Product',
              'entity_id': '5',
              'user': 3,
              'user_name': 'Admin',
              'created_at': '2026-12-06T10:00:00Z',
              'old_values': {'name': 'Sut'},
              'new_values': {'name': 'Yangi sut'},
            },
          ],
          'next': null,
        });
      }),
    );
    final session = Cashier(prefs, apiFactory: (_) => api);
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('admin', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: StoreManagement(session: session, onSignOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bo‘limlar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audit jurnali'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Audit filtrlari'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amal'),
      'update',
    );
    await tester.tap(find.text('Qo‘llash'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['action'], 'update');
    await tester.tap(find.text('update · Product'));
    await tester.pumpAndSettle();
    expect(find.text('Audit tafsilotlari'), findsOneWidget);
    expect(find.textContaining('Yangi sut'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
