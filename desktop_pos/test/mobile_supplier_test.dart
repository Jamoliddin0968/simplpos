import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_supplier.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets('supplier profile saves edits and opens the statement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var supplier = <String, dynamic>{
      'id': 2,
      'name': 'Baraka',
      'debt_balance': '90000',
      'is_active': true,
    };
    Map<String, dynamic>? saved;
    Map<String, dynamic>? payment;
    String? cancellationReason;
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, body) async {
        switch (request.uri.path) {
          case '/api/v1/auth/login/':
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 4,
                'permissions': [
                  'purchase.create',
                  'supplier.manage',
                  'supplier.payment',
                ],
              },
            });
          case '/api/v1/suppliers/2/':
            if (request.method == 'PATCH') {
              saved = jsonDecode(body) as Map<String, dynamic>;
              supplier = {...supplier, ...saved!};
            }
            return jsonResponse(supplier);
          case '/api/v1/payment-methods/':
            return jsonResponse([
              {'id': 4, 'name': 'Naqd', 'is_active': true},
            ]);
          case '/api/v1/purchases/':
            expect(request.uri.queryParameters['supplier'], '2');
            return jsonResponse([
              {'id': 12, 'number': 'K-000012'},
            ]);
          case '/api/v1/suppliers/2/pay/':
            payment = jsonDecode(body) as Map<String, dynamic>;
            supplier['debt_balance'] = '70000';
            return jsonResponse({'id': 1}, 201);
          case '/api/v1/supplier-payments/1/':
            return jsonResponse({
              'number': 'P-000001',
              'supplier_name': 'Baraka Savdo',
              'amount': '20000',
              'status': 'active',
            });
          case '/api/v1/supplier-payments/1/cancel/':
            cancellationReason = (jsonDecode(body) as Map)['reason'] as String;
            return jsonResponse({'status': 'cancelled'});
          case '/api/v1/suppliers/2/statement/':
            return jsonResponse({
              'opening_balance': '0',
              'debit': '90000',
              'credit': '0',
              'closing_balance': '90000',
              'rows': [
                {
                  'amount': '90000',
                  'balance_after': '90000',
                  'created_at': '2026-12-06T10:00:00Z',
                  'note': 'Kirim 12',
                },
              ],
            });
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
      MaterialApp(
        home: MobileSupplier(session: session, supplier: supplier),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tahrirlash'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Baraka Savdo');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(saved?['name'], 'Baraka Savdo');
    expect(find.text('Baraka Savdo'), findsOneWidget);
    await tester.tap(find.text('Ta’minotchiga to‘lov'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Umumiy to‘lov'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('K-000012').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Summa'),
      '20000',
    );
    await tester.tap(find.text('To‘lovni saqlash'));
    await tester.pumpAndSettle();
    expect(payment, {
      'amount': '20000.00',
      'payment_method': 4,
      'purchase': 12,
      'shift': null,
      'note': '',
    });
    expect(find.text('70 000 so‘m'), findsOneWidget);
    await tester.tap(find.text('Hisob-kitob tarixi'));
    await tester.pumpAndSettle();
    expect(find.text('Yakuniy qoldiq'), findsOneWidget);
    expect(find.textContaining('Kirim 12'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    unawaited(
      showMobileSupplierPayment(
        tester.element(find.byType(MobileSupplier)),
        session,
        {'id': 1},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('To‘lovni bekor qilish'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Sabab'),
      'Sinov',
    );
    await tester.tap(find.text('Bekor qilishni tasdiqlash'));
    await tester.pumpAndSettle();
    expect(cancellationReason, 'Sinov');
    expect(tester.takeException(), isNull);
  });
}
