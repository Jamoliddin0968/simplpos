import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/app.dart';
import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';

import 'support/mock_adapter.dart';

const android = TargetPlatformVariant({TargetPlatform.android});

Future<void> start(WidgetTester tester, MockAdapter adapter) async {
  tester.view.physicalSize = const Size(320, 694);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final api = PosApi('https://example.com', adapter: adapter);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(prefs),
        apiFactoryProvider.overrideWithValue((_) => api),
      ],
      child: const SimplPosApp(),
    ),
  );
  await tester.enterText(find.byType(TextField).at(0), 'test');
  await tester.enterText(find.byType(TextField).at(1), 'password');
  await tester.tap(find.text('Kirish'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Manager can view reports and create a product without a shift',
    (tester) async {
      final visited = <String>[];
      Json? created;
      await start(
        tester,
        MockAdapter((request, body) async {
          visited.add(request.uri.path);
          if (request.uri.path == '/api/v1/products/' &&
              request.method == 'POST') {
            created = map(jsonDecode(body));
            return jsonResponse({'id': 13, ...created!}, 201);
          }
          return jsonResponse(switch (request.uri.path) {
            '/api/v1/auth/login/' => {
              'access': 'token',
              'user': {
                'id': 1,
                'username': 'manager',
                'permissions': [
                  'report.sales',
                  'product.view',
                  'product.manage',
                ],
              },
            },
            '/api/v1/reports/dashboard/' => {
              'today': {'total': '54000', 'count': 2},
            },
            '/api/v1/units/' => [
              {'id': 1, 'name': 'Dona'},
            ],
            '/api/v1/price-types/' => [
              {'id': 2, 'is_default': true},
            ],
            '/api/v1/products/' => {
              'results': [
                if (created != null)
                  {
                    'id': 13,
                    'name': created!['name'],
                    'stock_quantity': '0',
                    'unit_name': 'dona',
                  },

                {
                  'id': 12,
                  'name': 'Sut',
                  'stock_quantity': '4.000',
                  'unit_name': 'dona',
                  'retail_price': '27000.00',
                },
              ],
            },
            _ => throw StateError('Unexpected request: ${request.uri}'),
          });
        }),
      );
      expect(find.text('Boshqaruv'), findsOneWidget);
      expect(find.text('54 000 so‘m'), findsOneWidget);
      expect(find.text('Kassa'), findsNothing);
      await tester.tap(find.text('Tovarlar va qoldiq'));
      await tester.pumpAndSettle();
      expect(find.text('Sut'), findsOneWidget);
      await tester.tap(find.byTooltip('Yangi'));
      await tester.pumpAndSettle();
      final inputs = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(inputs.at(0), 'Non');
      await tester.enterText(inputs.at(1), '47800009');
      await tester.enterText(inputs.at(2), '15000');
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Non'), findsOneWidget);
      final base = rows(created!['packages']).single;
      expect(base['barcodes'], ['47800009']);
      expect(rows(base['prices']).single['price'], '15000');
      expect(visited, isNot(contains('/api/v1/cash-registers/')));
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'Android cashier confirms terminal payment and retries the same sale after a server error',
    (tester) async {
      final submissions = <Json>[];
      await start(
        tester,
        MockAdapter((request, body) async {
          if (request.uri.path == '/api/v1/sales/') {
            submissions.add(map(jsonDecode(body)));
            if (submissions.length == 1) {
              return jsonResponse({'detail': 'Unavailable'}, 503);
            }
          }
          return jsonResponse(switch (request.uri.path) {
            '/api/v1/auth/login/' => {
              'access': 'token',
              'user': {
                'id': 7,
                'username': 'cashier',
                'permissions': ['sale.create', 'shift.open'],
              },
            },
            '/api/v1/cash-registers/' => [
              {'id': 1, 'name': 'A17', 'is_active': true},
            ],
            '/api/v1/settings/' => {'name': 'Sinov do‘koni'},
            '/api/v1/payment-methods/' => [
              {'id': 1, 'name': 'Naqd', 'type': 'cash', 'is_active': true},
              {'id': 2, 'name': 'Karta', 'type': 'card', 'is_active': true},
            ],
            '/api/v1/shifts/current/' => {
              'id': 2,
              'active_cashier': {'id': 7},
            },
            '/api/v1/products/' => {'results': []},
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
            '/api/v1/sales/quote/' => {'total': '12000', 'subtotal': '12000'},
            '/api/v1/sales/' => {
              'number': 'S-7',
              'total_amount': '12000',
              'items': [],
              'payments': [],
            },
            _ => throw StateError('Unexpected request: ${request.uri}'),
          });
        }),
      );

      expect(find.byTooltip('Kamera'), findsOneWidget);
      await tester.tap(find.byTooltip('Qidirish'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Yopish'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final scan = find.byType(TextField).first;
      await tester.enterText(scan, '47800001');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Sut'), findsOneWidget);
      await tester.tap(find.textContaining('12 000 so‘m').last);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank terminali · Karta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yakunlash'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(submissions, isEmpty);
      await tester.ensureVisible(find.text('Terminal to‘lovini boshlash'));
      await tester.tap(find.text('Terminal to‘lovini boshlash'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('terminal:')),
        hasLength(1),
      );
      await tester.tap(find.text('Bekor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminal to‘lovini davom ettirish'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(CheckboxListTile));
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        false,
      );
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bekor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminal to‘lovini davom ettirish'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(CheckboxListTile));
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        true,
      );
      await tester.tap(find.text('Yakunlash'));
      await tester.pumpAndSettle();
      expect(submissions, hasLength(1));
      await tester.ensureVisible(
        find.text(
          'Oldingi sotuv javobi kelmadi. Terminaldan qayta to‘lov olmang. Sotuvni shu ma’lumotlar bilan yuboring.',
        ),
      );
      expect(
        find.text(
          'Oldingi sotuv javobi kelmadi. Terminaldan qayta to‘lov olmang. Sotuvni shu ma’lumotlar bilan yuboring.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Yakunlash'));
      await tester.pumpAndSettle();
      expect(submissions, hasLength(2));
      expect(submissions[0], submissions[1]);
      expect(
        prefs.getKeys().where((key) => key.startsWith('terminal:')),
        isEmpty,
      );
      expect(rows(submissions[1]['payments']).single['payment_method_id'], 2);
      expect(tester.takeException(), isNull);
    },
    variant: android,
  );
}
