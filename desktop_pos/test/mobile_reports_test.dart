import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_reports.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets('profit report retries failure and sends period and grouping', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final requests = <Uri>[];
    var first = true;
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, _) async {
        if (request.path == 'auth/login/') {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['report.profit'],
            },
          });
        }
        requests.add(request.uri);
        if (first) {
          first = false;
          return jsonResponse({'detail': 'Unavailable'}, 503);
        }
        return jsonResponse({
          'summary': {'revenue': '12000', 'net_profit': '4000'},
          'rows': [],
        });
      }),
    );
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MobileReport(session: session, kind: MobileReportKind.profit),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Qayta urinish'), findsOneWidget);
    await tester.tap(find.text('Qayta urinish'));
    await tester.pumpAndSettle();
    expect(find.text('12 000 so‘m'), findsOneWidget);
    expect(requests.last.path, '/api/v1/reports/profit/');
    expect(
      requests.last.queryParameters['date_from'],
      matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
    );
    expect(requests.last.queryParameters['date_to'], isNotNull);
    await tester.tap(find.text('Tovar bo‘yicha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kun bo‘yicha').last);
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['group_by'], 'day');
    expect(tester.takeException(), isNull);
  });

  testWidgets('reports enforce permission before requesting data', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final session = Cashier(await SharedPreferences.getInstance());
    session.user = {
      'permissions': ['report.sales'],
    };
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MobileReport(session: session, kind: MobileReportKind.profit),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ushbu hisobotga ruxsat yo‘q.'), findsOneWidget);
    expect(find.byTooltip('Yangilash'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ABC hides restricted profit and stock report uses current state',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final requests = <Uri>[];
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, _) async {
          if (request.path == 'auth/login/') {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['report.sales', 'report.stock'],
              },
            });
          }
          requests.add(request.uri);
          if (request.path == 'reports/abc/') {
            return jsonResponse({
              'rows': [
                {
                  'name': 'Sut',
                  'abc': 'A',
                  'quantity': 1,
                  'revenue': 11000,
                  'profit': 5000,
                },
              ],
              'dead_stock': [],
            });
          }
          return jsonResponse({
            'total_value': 8000,
            'products_in_stock': 1,
            'by_category': [],
            'low_stock': [],
            'expiring': [],
          });
        }),
      );
      final session = Cashier(
        await SharedPreferences.getInstance(),
        apiFactory: (_) => api,
      );
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReport(session: session, kind: MobileReportKind.abc),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['dead_days'], '30');
      expect(find.text('A · Sut'), findsOneWidget);
      expect(find.text('5 000 so‘m'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReport(session: session, kind: MobileReportKind.stock),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests.last.path, '/api/v1/reports/stock/');
      expect(requests.last.queryParameters, isEmpty);
      expect(find.text('8 000 so‘m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
