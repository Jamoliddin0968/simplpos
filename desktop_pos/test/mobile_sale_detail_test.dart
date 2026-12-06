import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_sale_detail.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets('admin returns a partially returned sale into a selected shift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Json? submitted;
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, body) async {
        switch (request.uri.path) {
          case '/api/v1/auth/login/':
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 3,
                'permissions': [
                  'sale.create',
                  'sale.view_all',
                  'sale.return',
                  'report.cashier',
                ],
              },
            });
          case '/api/v1/sales/2/':
            return jsonResponse({
              'id': 2,
              'number': 'S-000002',
              'status': submitted == null ? 'partially_returned' : 'returned',
              'total_amount': '24000',
              'items': [
                {
                  'id': 5,
                  'product_name': 'Sut',
                  'package_name': 'dona',
                  'quantity': '2',
                  'returned_quantity': submitted == null ? '1' : '2',
                  'unit_price': '12000',
                  'net_total': '24000',
                  'cost_amount': '15000',
                },
              ],
            });
          case '/api/v1/payment-methods/':
            return jsonResponse([
              {'id': 1, 'name': 'Naqd', 'is_active': true},
            ]);
          case '/api/v1/shifts/':
            expect(request.uri.queryParameters['status'], 'open');
            return jsonResponse([
              {'id': 9, 'cash_register_name': '1-kassa'},
            ]);
          case '/api/v1/sales/2/return/':
            submitted = map(jsonDecode(body));
            return jsonResponse({
              'number': 'R-000003',
              'total_amount': '12000',
            }, 201);
          default:
            throw StateError('Unexpected request: ${request.uri.path}');
        }
      }),
    );
    final session = Cashier(prefs, apiFactory: (_) => api);
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(home: MobileSaleDetail(session: session, id: 2)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Tannarx'), findsNothing);
    final openReturn = find.widgetWithText(OutlinedButton, 'Qaytarish');
    await tester.ensureVisible(openReturn);
    await tester.tap(openReturn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Qaytariladi'),
      '1',
    );
    await tester.tap(find.text('Ochiq smena'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#9 · 1-kassa').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pul qaytarish usuli'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Naqd').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Sabab'),
      'Sinov',
    );
    await tester.tap(find.text('Qaytarishni rasmiylashtirish'));
    await tester.pumpAndSettle();
    expect(submitted, {
      'shift_id': 9,
      'refund_method_id': 1,
      'reason': 'Sinov',
      'items': [
        {'sale_item_id': 5, 'quantity': '1', 'marking_codes': []},
      ],
    });
    await tester.tap(find.text('Yopish'));
    await tester.pumpAndSettle();
    expect(find.text('Qaytarilgan'), findsOneWidget);
    expect(openReturn, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
