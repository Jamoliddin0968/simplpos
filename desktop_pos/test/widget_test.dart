import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/data/local_readiness.dart';
import 'package:simplpos_cashier/presentation/screens/local_startup.dart';
import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/app.dart';
import 'package:simplpos_cashier/domain/slip.dart';
import 'package:simplpos_cashier/data/slip_printer.dart';

import 'support/mock_adapter.dart';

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
    'sale.debt',
    'customer.payment',
    'customer.manage',
  ],
};

void main() {
  test('local readiness requires the SimplPOS response', () async {
    for (final (status, payload, expected) in [
      (200, {'app': 'simplpos-local', 'ready': true}, true),
      (200, {'app': 'another-local-service', 'ready': true}, false),
      (503, {'app': 'simplpos-local', 'ready': false}, false),
    ]) {
      final client = Dio()
        ..httpClientAdapter = MockAdapter((request, _) async {
          expect(
            request.uri.toString(),
            'http://127.0.0.1:8000/_simplpos/ready',
          );
          return jsonResponse(payload, status);
        });
      addTearDown(client.close);
      expect(await isLocalServerReady(client), expected);
    }
  });

  testWidgets(
    'local startup shows a retry and opens cashier when the API recovers',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            localReadinessProvider.overrideWith((ref) async => ++attempts > 1),
          ],
          child: const MaterialApp(home: LocalStartup()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Mahalliy SimplPOS serveri ishlamayapti.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(find.text('Kirish'), findsOneWidget);
      expect(attempts, 2);
    },
  );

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
        adapter: MockAdapter((request, _) async {
          switch (request.uri.path) {
            case '/api/v1/auth/login/':
              return jsonResponse({
                'access': 'old',
                'refresh': 'refresh',
                'user': user,
              });
            case '/api/v1/auth/refresh/':
              refreshes++;
              return jsonResponse({'access': 'new'});
            default:
              return request.headers['Authorization'] == 'Bearer new'
                  ? jsonResponse({'name': 'Shop'})
                  : jsonResponse({'detail': 'Expired'}, 401);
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

  test(
    'Retrofit preserves the API prefix, array body and failed redirect',
    () async {
      final api = PosApi(
        'https://example.com/store/api/v1/',
        adapter: MockAdapter((request, body) async {
          expect(request.followRedirects, isFalse);
          switch (request.uri.path) {
            case '/store/api/v1/auth/login/':
              expect(request.headers['Authorization'], isNull);
              expect(jsonDecode(body), {
                'username': 'cashier',
                'password': 'secret',
              });
              return jsonResponse({'access': 'token', 'user': user});
            case '/store/api/v1/inventories/3/items/':
              expect(request.method, 'POST');
              expect(request.headers['Authorization'], 'Bearer token');
              expect(jsonDecode(body), [
                {'id': 8, 'actual_quantity': '12.125'},
              ]);
              return jsonResponse({'results': []});
            case '/store/api/v1/settings/':
              return ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['https://example.net/'],
                },
              );
            default:
              throw StateError('Unexpected request: ${request.uri}');
          }
        }),
      );
      addTearDown(api.close);
      await api.login('cashier', 'secret');
      await api.countInventory(3, 8, '12.125');
      await expectLater(
        api.get('settings/'),
        throwsA(isA<PosError>().having((error) => error.status, 'status', 302)),
      );
      await expectLater(
        api.get('../settings/'),
        throwsA(
          isA<PosError>().having(
            (error) => error.message,
            'message',
            'API manzili noto‘g‘ri.',
          ),
        ),
      );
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

  for (final (width, payment) in [
    (1440.0, 'cash'),
    (1024.0, 'card'),
    (1280.0, 'mixed'),
    (1100.0, 'debt'),
  ]) {
    testWidgets(
      'cashier uses POS screens and closes shift at ${width.toInt()} px ($payment)',
      (tester) async {
        tester.view.physicalSize = Size(width, payment == 'mixed' ? 720 : 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        Json? checkout;
        final desktopCatalog = width == 1440;
        final productQueries = <Map<String, String>>[];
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
          adapter: MockAdapter((request, body) async {
            final path = request.uri.path;
            if (path == '/api/v1/products/') {
              productQueries.add(request.uri.queryParameters);
            }
            if (path == '/api/v1/sales/quote/') {
              final payload = map(jsonDecode(body));
              if (minor(payload['receipt_discount']) > 0 &&
                  payload['approver_pin'] != '1234') {
                return jsonResponse({'detail': 'Chegirma limitdan oshdi'}, 400);
              }
            }
            final result = switch (path) {
              '/api/v1/auth/login/' => {
                'access': 'token',
                'refresh': 'refresh',
                'user': {
                  ...user,
                  if (payment == 'cash')
                    'permissions': [
                      ...user['permissions'] as List<String>,
                      'sale.discount',
                      if (desktopCatalog) 'product.view',
                    ],
                },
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
                {
                  'id': 2,
                  'name': 'Karta',
                  'type': 'card',
                  'is_active': true,
                  'requires_reference': true,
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
              '/api/v1/categories/' => [
                {'id': 21, 'name': 'Oziq-ovqat'},
              ],
              '/api/v1/products/' => {
                if (desktopCatalog &&
                    request.uri.queryParameters['page'] == '1')
                  'next': '?page=2',
                'results': [
                  {'id': 8, 'name': 'Marked product', 'retail_price': '12000'},
                ],
              },
              '/api/v1/products/8/' => {
                'id': 8,
                'name': 'Marked product',
                'stock_quantity': '10',
                'requires_marking': true,
                'packages': [
                  {
                    'id': 9,
                    'name': 'single',
                    'is_active': true,
                    'is_base': true,
                    'ratio': '1',
                    'prices': [
                      {'price': '12000'},
                    ],
                  },
                  {
                    'id': 10,
                    'name': 'box',
                    'is_active': true,
                    'ratio': '2',
                    'prices': [
                      {'price': '24000'},
                    ],
                  },
                ],
              },
              '/api/v1/customers/' when request.method == 'POST' => {
                'id': 4,
                'full_name': 'New Customer',
                'phone': '+998901234567',
                'default_debt_days': 7,
              },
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
              requests[path] = map(jsonDecode(body));
            }
            if (path == '/api/v1/sales/' && request.method == 'POST') {
              checkout = map(jsonDecode(body));
            }
            return jsonResponse(result, path == '/api/v1/sales/' ? 201 : 200);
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
          await tester.pump();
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
        await tap('Boshqaruv');
        expect(find.text('Boshqaruv'), findsOneWidget);
        await tap('Kassa');
        expect(find.text('Cheklar'), findsOneWidget);

        if (desktopCatalog) {
          await tap('Oziq-ovqat');
          final nextPage = find.byTooltip('Keyingi sahifa');
          await tester.ensureVisible(nextPage);
          await tester.tap(nextPage);
          await tester.pumpAndSettle();
          expect(
            productQueries.any(
              (query) => query['category'] == '21' && query['page'] == '2',
            ),
            isTrue,
          );
          await tap('Marked product');
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.f2);
          await tester.pumpAndSettle();
          expect(find.text('Tovar qidirish (F2)'), findsOneWidget);
          await tap('Marked product');
        }
        await tap('single');
        expect(find.text('Markirovka: Marked product'), findsOneWidget);
        final markField = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        );
        await tester.enterText(markField, 'DM-001');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Markirovka 1 / 1'), findsOneWidget);
        final removeLine = find.byTooltip('O‘chirish').last;
        await tester.ensureVisible(removeLine);
        await tester.pumpAndSettle();
        await tester.tap(removeLine);
        await tester.pumpAndSettle();
        expect(
          find.text('Marked product'),
          desktopCatalog ? findsOneWidget : findsNothing,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        expect(find.text('Mijoz (F4)'), findsOneWidget);
        await tap('Test Mijoz · +99890');
        expect(find.textContaining('Test Mijoz'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.f4);
        await tester.pumpAndSettle();
        await tap('Yangi mijoz');
        final customerFields = find.descendant(
          of: find.byType(AlertDialog).last,
          matching: find.byType(TextFormField),
        );
        await tester.enterText(customerFields.first, 'New Customer');
        await tester.enterText(customerFields.last, '+998901234567');
        await tap('Saqlash');
        expect(requests['/api/v1/customers/']?['full_name'], 'New Customer');
        if (payment != 'debt') {
          await tester.sendKeyEvent(LogicalKeyboardKey.f4);
          await tester.pumpAndSettle();
          await tap('Mijozsiz');
        }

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
        if (payment == 'cash') {
          final receiptDiscount = find
              .byWidgetPredicate(
                (widget) =>
                    widget is TextField && widget.decoration?.hintText == '0',
              )
              .last;
          await tester.enterText(receiptDiscount, '100');
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          await tap('Tasdiqlash');
          expect(find.text("Menejer tasdig'i"), findsOneWidget);
          await tap('Tasdiqlash');
          expect(find.text('Login va PIN kiriting.'), findsOneWidget);
          await tester.enterText(dialogFields().first, 'manager');
          await tester.enterText(dialogFields().last, '1234');
          await tap('Tasdiqlash');
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pumpAndSettle();
        expect(find.text("To'lov"), findsOneWidget);
        if (payment == 'card') {
          await tap('Hammasi Karta');
        } else if (payment == 'mixed') {
          expect(find.text('0').hitTestable(), findsOneWidget);
          expect(find.text('⌫').hitTestable(), findsOneWidget);
          final fields = dialogFields();
          await tester.enterText(fields.at(0), '7000');
          await tester.enterText(fields.at(1), '5000');
        }
        if (payment == 'debt') {
          await tester.enterText(dialogFields().first, '7000');
        }
        if (payment == 'card' || payment == 'mixed') {
          final reference = find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.hintText == 'Tranzaksiya raqami',
          );
          await tester.enterText(reference, 'REF-7');
        }
        await tap(payment == 'debt' ? 'Nasiya bilan yakunlash' : 'Yakunlash');
        expect(
          find.text('Chek S-000001'),
          findsOneWidget,
          reason: tester
              .widgetList<Text>(
                find.descendant(
                  of: find.byType(AlertDialog),
                  matching: find.byType(Text),
                ),
              )
              .map((text) => text.data)
              .join(' | '),
        );
        expect(checkout?['shift_id'], 2);
        if (payment == 'cash') {
          expect(checkout?['receipt_discount'], '100.00');
          expect(checkout?['approver_username'], 'manager');
          expect(checkout?['approver_pin'], '1234');
        }
        if (payment == 'debt') {
          expect(checkout?['customer_id'], 4);
          expect(
            checkout?['debt_due_date'],
            isoDate(DateTime.now().add(const Duration(days: 7))),
          );
        }
        expect(checkout?['payments'], [
          if (payment == 'card' || payment == 'mixed')
            {
              'payment_method_id': 2,
              'amount': payment == 'card' ? '12000.00' : '5000.00',
              'transaction_ref': 'REF-7',
            },
          if (payment != 'card')
            {
              'payment_method_id': 1,
              'amount': payment == 'cash' ? '12000.00' : '7000.00',
              'received_amount': payment == 'cash' ? '12000.00' : '7000.00',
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
      variant: const TargetPlatformVariant({TargetPlatform.windows}),
    );
  }
}
