import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_customer_payments.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'customer payment journal filters, pages and cancels with status recovery',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final queries = <Uri>[];
      var failList = true;
      var cancelCount = 0;
      String? reason;
      var status = 'active';
      Json payment() => {
        'id': 8,
        'number': 'MT-000008',
        'customer': 4,
        'customer_name': 'Aliyev Vali',
        'payment_method_name': 'Naqd',
        'amount': '50000.00',
        'shift': 9,
        'received_by_name': 'Admin',
        'status': status,
        'note': 'Qarz uchun',
        'created_at': '2026-12-07T10:00:00Z',
        'allocations': [
          {'sale_id': 12, 'sale_number': 'S-000012', 'amount': '50000.00'},
        ],
      };
      final client = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, body) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': [
                  'report.sales',
                  'customer.payment',
                  'customer.manage',
                ],
              },
            });
          }
          if (request.uri.path == '/api/v1/customer-payments/') {
            queries.add(request.uri);
            if (failList) {
              failList = false;
              return jsonResponse({'detail': 'Server unavailable'}, 503);
            }
            final second = request.uri.queryParameters['page'] == '2';
            return jsonResponse({
              'results': [payment()],
              'next': second ? null : 'next',
            });
          }
          if (request.uri.path == '/api/v1/customer-payments/8/') {
            return jsonResponse(payment());
          }
          if (request.uri.path == '/api/v1/customer-payments/8/cancel/') {
            cancelCount++;
            reason = map(jsonDecode(body))['reason'] as String?;
            status = 'cancelled';
            return jsonResponse({'detail': 'Response unavailable'}, 503);
          }
          throw StateError('Unexpected route: ${request.uri.path}');
        }),
      );
      final session = Cashier(prefs, apiFactory: (_) => client);
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('admin', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(home: MobileCustomerPayments(session: session)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keyingi'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['page'], '2');
      await tester.tap(find.text('Barchasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Faol').last);
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['status'], 'active');
      expect(queries.last.queryParameters['page'], '1');

      await tester.enterText(find.byType(TextField), 'Aliyev');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['search'], 'Aliyev');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      await tester.tap(find.text('MT-000008 · 50 000 so‘m'));
      await tester.pumpAndSettle();
      expect(find.text('S-000012'), findsOneWidget);
      final cancel = find.widgetWithText(
        OutlinedButton,
        'To‘lovni bekor qilish',
      );
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Xato qabul');
      await tester.tap(find.text('Bekor qilishni tasdiqlash'));
      await tester.pumpAndSettle();
      expect(cancelCount, 1);
      expect(reason, 'Xato qabul');
      await tester.scrollUntilVisible(cancel, 150);
      final disabled = tester.widget<OutlinedButton>(cancel);
      expect(disabled.onPressed, isNull);
      await tester.ensureVisible(find.text('To‘lov holatini tekshirish'));
      await tester.tap(find.text('To‘lov holatini tekshirish'));
      await tester.pumpAndSettle();
      expect(find.text('Bekor qilingan'), findsOneWidget);
      expect(cancel, findsNothing);
      expect(cancelCount, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['status'], 'active');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'journal does not request data without customer payment permission',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final session = Cashier(prefs);
      addTearDown(session.dispose);
      session.user = {'id': 1, 'permissions': <String>[]};
      await tester.pumpWidget(
        MaterialApp(home: MobileCustomerPayments(session: session)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bu bo‘lim uchun ruxsat yo‘q.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    },
  );

  testWidgets('payment-only viewer sees allocations without cancellation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final client = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, _) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['report.sales', 'customer.payment'],
            },
          });
        }
        return jsonResponse({
          'id': 3,
          'number': 'MT-000003',
          'status': 'active',
          'amount': '12000',
          'customer_name': 'Vali',
          'allocations': [],
        });
      }),
    );
    final session = Cashier(prefs, apiFactory: (_) => client);
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('viewer', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(home: MobileCustomerPaymentDetail(session: session, id: 3)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Avans'), findsOneWidget);
    expect(find.text('To‘lovni bekor qilish'), findsNothing);
    expect(find.text('Mijoz kartasi'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
