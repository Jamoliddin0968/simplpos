import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/app.dart';
import 'package:simplpos_cashier/domain/slip.dart';
import 'package:simplpos_cashier/data/slip_printer.dart';

http.Response response(Object? value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=UTF-8'},
);

const user = {
  'id': 7,
  'username': 'cashier',
  'full_name': 'Test Cashier',
  'permissions': [
    'sale.create',
    'shift.open',
    'shift.close',
    'cash.operation',
    'sale.return',
    'customer.payment',
    'customer.manage',
  ],
};

void main() {
  test('API uses HTTPS outside loopback and resolves its prefix', () {
    expect(PosApi.parseBase('https://example.com').path, '/api/v1/');
    expect(
      PosApi.parseBase('https://example.com/pos/api/v1').path,
      '/pos/api/v1/',
    );
    expect(PosApi.parseBase('http://127.0.0.1:8000').scheme, 'http');
    expect(
      () => PosApi.parseBase('http://example.com'),
      throwsA(isA<PosError>()),
    );
  });

  test(
    'expired access token refreshes once and retries the original request',
    () async {
      var refreshes = 0;
      final api = PosApi(
        'https://example.com',
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/api/v1/auth/login/':
              return response({
                'access': 'old',
                'refresh': 'refresh',
                'user': user,
              });
            case '/api/v1/auth/refresh/':
              refreshes++;
              return response({'access': 'new'});
            default:
              return request.headers['Authorization'] == 'Bearer new'
                  ? response({'name': 'Shop'})
                  : response({'detail': 'Expired'}, 401);
          }
        }),
      );
      await api.login('cashier', 'secret');
      final values = await Future.wait([
        api.get('settings/'),
        api.get('settings/'),
      ]);
      expect(values, [
        {'name': 'Shop'},
        {'name': 'Shop'},
      ]);
      expect(refreshes, 1);
      api.close();
    },
  );

  test('receipt PDF contains a valid PDF header', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final pdf = await buildSlip(
      receiptRows(
        {'name': 'Do‘kon Тест'},
        {
          'number': 'S-000001',
          'total_amount': '12000.00',
          'items': [],
          'payments': [],
        },
      ),
    );
    expect(ascii.decode(pdf.take(4).toList()), '%PDF');
  });

  for (final width in [1440.0, 1024.0]) {
    testWidgets(
      'cashier uses POS screens and closes shift at ${width.toInt()} px',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        Json? checkout;
        final requests = <String, Json>{};
        const report = {
          'shift_id': 2,
          'by_method': [
            {
              'payment_method_id': 1,
              'payment_method': 'Naqd',
              'expected': '12000',
            },
          ],
        };
        final api = PosApi(
          'https://example.com',
          client: MockClient((request) async {
            final path = request.url.path;
            final result = switch (path) {
              '/api/v1/auth/login/' => {
                'access': 'token',
                'refresh': 'refresh',
                'user': user,
              },
              '/api/v1/cash-registers/' => [
                {'id': 1, 'name': '1-kassa', 'is_active': true},
                {'id': 2, 'name': '2-kassa', 'is_active': true},
              ],
              '/api/v1/payment-methods/' => [
                {
                  'id': 1,
                  'name': 'Naqd',
                  'type': 'cash',
                  'is_active': true,
                  'requires_reference': false,
                },
              ],
              '/api/v1/settings/' => {'name': 'Test do‘kon'},
              '/api/v1/shifts/current/' => null,
              '/api/v1/shifts/open/' => {
                'id': 2,
                'active_cashier': {'id': 7, 'name': 'Test Cashier'},
              },
              '/api/v1/products/scan/' => {
                'product_id': 5,
                'product_name': 'Sut',
                'package_id': 6,
                'package_name': 'dona',
                'quantity': '1',
                'ratio': '1',
                'unit_price': '12000',
                'stock_quantity': '10',
              },
              '/api/v1/sales/quote/' => {
                'total': '12000',
                'subtotal': '12000',
                'lines': [
                  {'total': '12000', 'unit_price': '12000'},
                ],
              },
              '/api/v1/products/' => <Json>[],
              '/api/v1/customers/' => [
                {
                  'id': 3,
                  'full_name': 'Test Mijoz',
                  'phone': '+99890',
                  'debt_balance': '5000',
                },
              ],
              '/api/v1/customers/3/pay/' => {'id': 22},
              '/api/v1/sales/find/' => {
                'id': 9,
                'number': 'S-000009',
                'status': 'completed',
                'total_amount': '12000',
                'items': [
                  {
                    'id': 11,
                    'product_name': 'Sut',
                    'package_name': 'dona',
                    'quantity': '1',
                    'net_total': '12000',
                  },
                ],
              },
              '/api/v1/sales/9/return/' => {'id': 23, 'number': 'R-000001'},
              '/api/v1/cash-operations/' => {'id': 21},
              '/api/v1/shifts/2/report/' => report,
              '/api/v1/shifts/2/close/' => report,
              '/api/v1/sales/' when request.method == 'GET' => <Json>[],
              '/api/v1/sales/' => {
                'number': 'S-000001',
                'total_amount': '12000',
                'items': [],
                'payments': [],
              },
              _ => throw StateError(path),
            };
            if (request.method == 'POST') {
              requests[path] = map(jsonDecode(request.body));
            }
            if (path == '/api/v1/sales/' && request.method == 'POST') {
              checkout = map(jsonDecode(request.body));
            }
            return response(result, path == '/api/v1/sales/' ? 201 : 200);
          }),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              apiFactoryProvider.overrideWithValue((_) => api),
            ],
            child: const SimplPosApp(),
          ),
        );
        Future<void> tap(String label) async {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: label);
        }

        await tap('Server sozlamalari');
        await tester.enterText(
          find.byType(TextFormField).last,
          'https://example.com',
        );
        await tap('Saqlash');
        expect(prefs.getString('api_url'), 'https://example.com/api/v1/');
        await tester.enterText(find.byType(TextFormField).at(0), 'cashier');
        await tester.enterText(find.byType(TextFormField).at(1), 'secret');
        await tester.tap(find.text('Kirish'));
        await tester.pumpAndSettle();
        expect(find.text('Kassani tanlang'), findsOneWidget);
        await tap('1-kassa');
        await tap('Smenani ochish');

        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
        await tester.pumpAndSettle();
        expect(find.text('Tovar qidirish (F2)'), findsOneWidget);
        await tap('Yopish');

        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        expect(find.text('Mijoz (F4)'), findsOneWidget);
        await tap('Test Mijoz · +99890');
        expect(find.textContaining('Test Mijoz'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        await tap('Mijozsiz');

        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.pumpAndSettle();
        expect(find.text("Qaytarish (chek bo'yicha)"), findsOneWidget);
        Finder dialogFields() => find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(dialogFields().first, '9');
        await tap('Topish');
        await tester.enterText(dialogFields().at(1), '1');
        await tester.enterText(dialogFields().last, 'Test return');
        await tap('Qaytarishni rasmiylashtirish');
        expect(requests['/api/v1/sales/9/return/']?['items'], [
          {'sale_item_id': 11, 'quantity': '1', 'marking_codes': []},
        ]);
        expect(find.text('Qaytarish rasmiylashtirildi'), findsOneWidget);
        Navigator.of(tester.element(find.byType(AlertDialog))).pop();
        await tester.pumpAndSettle();

        await tap("Qarz to'lovi");
        await tap('Test Mijoz · +99890');
        expect(find.text("Mijozdan qarz to'lovi"), findsOneWidget);
        await tester.tap(find.byType(DropdownButtonFormField<Object>));
        await tester.pumpAndSettle();
        await tap('Naqd');
        await tester.enterText(dialogFields().first, '500');
        await tap('Qabul qilish');
        expect(requests['/api/v1/customers/3/pay/']?['amount'], '500.00');

        await tap('Cheklar');
        expect(find.text('Smenadagi cheklar'), findsOneWidget);
        await tap('Yopish');
        await tap('X-hisobot');
        expect(find.byType(AlertDialog), findsOneWidget);
        await tap('Yopish');

        await tap('Kirim/chiqim');
        await tap('Saqlash');
        expect(find.text('Musbat summa va sababni kiriting.'), findsOneWidget);
        final movementFields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(movementFields.at(0), '500');
        await tester.enterText(movementFields.at(1), 'Inkassatsiya');
        await tap('Saqlash');
        expect(requests['/api/v1/cash-operations/'], {
          'shift': 2,
          'type': 'out',
          'amount': '500.00',
          'reason': 'Inkassatsiya',
        });
        await tester.enterText(find.byType(TextFormField).first, '123');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('Sut'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pumpAndSettle();
        expect(find.text("To'lov"), findsOneWidget);
        await tester.tap(find.text('Yakunlash'));
        await tester.pumpAndSettle();
        expect(find.text('Chek S-000001'), findsOneWidget);
        expect(checkout?['shift_id'], 2);
        expect(checkout?['payments'], [
          {
            'payment_method_id': 1,
            'amount': '12000.00',
            'received_amount': '12000.00',
          },
        ]);
        expect(
          checkout?['idempotency_key'],
          matches(RegExp(r'^[\da-f-]{36}$')),
        );
        expect(prefs.getKeys().where((k) => k.startsWith('cart:')), isEmpty);
        Navigator.of(tester.element(find.byType(AlertDialog))).pop();
        await tester.pumpAndSettle();

        await tap('Smenani yopish');
        final closeFields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(closeFields.first, '12000');
        await tap('Smenani yopish');
        expect(requests['/api/v1/shifts/2/close/']?['actual'], {
          '1': '12000.00',
        });
        await tap('Yopish');
        expect(find.text('Smenani ochish'), findsOneWidget);
        await tap('Chiqish');
        expect(find.text('Kirish'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
