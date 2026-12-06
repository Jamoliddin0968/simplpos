import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_customer_detail.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'customer card records partial payment and refreshes debt history',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      Json? payment;
      var submissions = 0;
      var reads = 0;
      final customer = {
        'id': 4,
        'full_name': 'Aliyev Vali',
        'phone': '+998901112233',
        'debt_balance': '165000.00',
      };
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, body) async {
          final path = request.uri.path;
          if (path == '/api/v1/customers/4/pay/') {
            submissions++;
            if (submissions > 1) {
              return jsonResponse({'detail': 'Server unavailable'}, 503);
            }
            payment = map(jsonDecode(body));
            return jsonResponse({'id': 5}, 201);
          }
          return jsonResponse(switch (path) {
            '/api/v1/auth/login/' => {
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': [
                  'report.sales',
                  'customer.payment',
                  'sale.create',
                ],
              },
            },
            '/api/v1/customers/4/' => {
              ...customer,
              'debt_balance': ++reads > 1 ? '115000.00' : '165000.00',
            },
            '/api/v1/customers/4/debts/' => [
              {
                'id': 2,
                'number': 'S-000002',
                'debt_remaining': '165000.00',
                'debt_paid_amount': '0.00',
                'debt_due_date': '2026-12-07',
              },
            ],
            '/api/v1/customer-payments/' =>
              payment == null
                  ? []
                  : [
                      {
                        'id': 5,
                        'number': 'CP-000005',
                        'amount': '50000.00',
                        'payment_method_name': 'Naqd',
                        'status': 'active',
                      },
                    ],
            '/api/v1/payment-methods/' => [
              {'id': 1, 'name': 'Naqd', 'is_active': true, 'type': 'cash'},
            ],
            _ => throw StateError('Unexpected request $path'),
          });
        }),
      );
      final session = Cashier(prefs, apiFactory: (_) => api);
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCustomerDetail(session: session, customer: customer),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('S-000002'), findsOneWidget);
      await tester.tap(find.text('Qarz to‘lovi'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '50000');
      await tester.tap(find.byType(DropdownButtonFormField<Object>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Naqd').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('To‘lovni qayd etish'));
      await tester.pumpAndSettle();
      expect(payment, {
        'payment_method': 1,
        'amount': '50000.00',
        'shift': null,
        'note': '',
      });
      expect(find.text('115 000 so‘m'), findsOneWidget);
      await tester.tap(find.text('To‘lovlar tarixi'));
      await tester.pumpAndSettle();
      expect(find.text('CP-000005 · 50 000 so‘m'), findsOneWidget);
      await tester.tap(find.text('Qarz to‘lovi'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '10000');
      await tester.tap(find.byType(DropdownButtonFormField<Object>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Naqd').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('To‘lovni qayd etish'));
      await tester.pumpAndSettle();
      expect(find.text('To‘lovlar tarixini tekshirish'), findsOneWidget);
      expect(find.text('To‘lovni qayd etish'), findsNothing);
      expect(submissions, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
