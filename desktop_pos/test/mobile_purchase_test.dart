import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/store_operations.dart';

import 'support/mock_adapter.dart';

void main() {
  for (final operation in ['receive', 'cancel']) {
    testWidgets(
      'purchase draft edits survive failure and $operation updates status',
      (tester) async {
        tester.view.physicalSize = const Size(320, 694);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final requests = <Json>[];
        var status = 'draft';
        final line = <String, dynamic>{
          'id': 5,
          'product': 2,
          'product_name': 'Sut',
          'package': 3,
          'package_name': 'dona',
          'quantity': '4.000',
          'cost_price': '7000.00',
          'total': '28000.00',
          'batch_number': '001B',
          'expiry_date': '2027-01-01',
          'new_retail_price': '11000.00',
        };
        var data = <String, dynamic>{
          'id': 1,
          'number': 'K-000001',
          'status': status,
          'supplier': 9,
          'supplier_name': 'Sut zavodi',
          'invoice_number': 'INV-01',
          'invoice_date': '2026-12-06',
          'note': 'Old note',
          'total_amount': '28000.00',
          'paid_amount': '0.00',
          'items': [line],
        };
        final api = PosApi(
          'https://example.com',
          adapter: MockAdapter((request, body) async {
            switch (request.uri.path) {
              case '/api/v1/auth/login/':
                return jsonResponse({
                  'access': 'token',
                  'user': {
                    'id': 1,
                    'permissions': [
                      'purchase.create',
                      if (operation == 'receive') 'purchase.receive',
                    ],
                  },
                });
              case '/api/v1/purchases/1/':
                if (request.method == 'PATCH') {
                  requests.add(map(jsonDecode(body)));
                  if (requests.length == 1) {
                    return jsonResponse({'detail': 'Please retry'}, 400);
                  }
                  data = {...data, ...requests.last};
                }
                return jsonResponse(data);
              case '/api/v1/purchases/1/receive/':
              case '/api/v1/purchases/1/cancel/':
                expect(request.method, 'POST');
                status = operation == 'receive' ? 'received' : 'cancelled';
                data = {...data, 'status': status};
                return jsonResponse(data);
              case '/api/v1/products/2/':
                return jsonResponse({
                  'id': 2,
                  'name': 'Sut',
                  'track_expiry': true,
                  'packages': [
                    {
                      'id': 3,
                      'name': 'dona',
                      'is_base': true,
                      'is_active': true,
                    },
                  ],
                });
              default:
                throw StateError('Unexpected ${request.uri.path}');
            }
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
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      StoreOperations(session).purchase(context, {'id': 1}),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (operation == 'cancel') {
          expect(find.text('Qabul qilish'), findsNothing);
        }
        await tester.ensureVisible(find.text('Tahrirlash'));
        await tester.tap(find.text('Tahrirlash'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Faktura raqami'),
          'INV-02',
        );
        await tester.ensureVisible(find.text('Sut').last);
        await tester.tap(find.text('Sut').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Miqdor'),
          '5.000',
        );
        await tester.tap(find.text('Qatorni saqlash'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Qoralama saqlash'));
        await tester.pumpAndSettle();
        expect(find.text('Please retry'), findsOneWidget);
        await tester.tap(find.text('Qoralama saqlash'));
        await tester.pumpAndSettle();
        expect(requests, hasLength(2));
        expect(requests.last, requests.first);
        expect(requests.last['invoice_number'], 'INV-02');
        expect(requests.last['invoice_date'], '2026-12-06');
        expect(rows(requests.last['items']).single, {
          'product': 2,
          'package': 3,
          'quantity': '5.000',
          'cost_price': '7000.00',
          'batch_number': '001B',
          'expiry_date': '2027-01-01',
          'new_retail_price': '11000.00',
        });
        final label = operation == 'receive'
            ? 'Qabul qilish'
            : 'Qoralamani bekor qilish';
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .text(operation == 'receive' ? 'Qabul qilish' : 'Bekor qilish')
              .last,
        );
        await tester.pumpAndSettle();
        expect(status, operation == 'receive' ? 'received' : 'cancelled');
        expect(find.text('Tahrirlash'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
