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
  testWidgets(
    'expanded product editor preserves packages on retry and edits accounting fields',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final submitted = <Json>[];
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, body) async {
          if (request.method == 'PATCH') {
            submitted.add(map(jsonDecode(body)));
            return jsonResponse(
              submitted.length == 1 ? {'detail': 'Try again'} : {'id': 1},
              submitted.length == 1 ? 400 : 200,
            );
          }
          return jsonResponse(switch (request.uri.path) {
            '/api/v1/auth/login/' => {
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': [
                  'product.manage',
                  'product.view',
                  'price.change',
                ],
              },
            },
            '/api/v1/units/' => [
              {'id': 1, 'name': 'Dona'},
            ],
            '/api/v1/price-types/' => [
              {'id': 2, 'name': 'Chakana', 'is_default': true},
            ],
            '/api/v1/products/1/' => {
              'id': 1,
              'name': 'Sut',
              'unit': 1,
              'sku': 'MILK',
              'min_stock': '2.000',
              'vat_percent': '12.00',
              'is_active': true,
              'packages': [
                {
                  'id': 11,
                  'name': 'dona',
                  'ratio': '1.000',
                  'is_base': true,
                  'barcodes': ['00123', '00999'],
                  'prices': [
                    {
                      'id': 4,
                      'price_type': 2,
                      'min_quantity': '1.000',
                      'price': '11000.00',
                    },
                  ],
                },
                {
                  'id': 12,
                  'name': 'yashik',
                  'ratio': '6.000',
                  'is_base': false,
                  'is_active': true,
                  'barcodes': ['00777'],
                  'prices': [
                    {
                      'id': 5,
                      'price_type': 2,
                      'min_quantity': '1.000',
                      'price': '60000.00',
                    },
                  ],
                },
              ],
            },
            _ => throw StateError('Unexpected ${request.uri}'),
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
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    StoreOperations(session).product(context, {'id': 1}),
                child: const Text('Edit'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      Finder field(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      await tester.enterText(field('Chakana narx'), '12500');
      await tester.ensureVisible(find.text('Hisob va soliq'));
      await tester.tap(find.text('Hisob va soliq'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(field('Minimal qoldiq'));
      await tester.enterText(field('Minimal qoldiq'), '8');
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(2));
      expect(submitted.first, submitted.last);
      final body = submitted.last;
      expect(body['sku'], 'MILK');
      expect(body['min_stock'], '8');
      expect(body['vat_percent'], '12.00');
      final packages = rows(body['packages']);
      expect(packages.first['barcodes'], ['00123', '00999']);
      expect(rows(packages.first['prices']).single['price'], '12500');
      expect(packages.last['id'], 12);
      expect(packages.last['barcodes'], ['00777']);
      expect(rows(packages.last['prices']).single['price'], '60000.00');
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Qadoqlar va shtrix-kodlar'));
      await tester.tap(find.text('Qadoqlar va shtrix-kodlar'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('yashik'));
      await tester.tap(find.text('yashik'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Asosiy birlikdagi miqdor'), '0');
      await tester.tap(find.text('Saqlash').last);
      await tester.pumpAndSettle();
      expect(find.text('Sonni to‘g‘ri kiriting.'), findsOneWidget);
      await tester.enterText(field('Asosiy birlikdagi miqdor'), '12');
      await tester.enterText(
        field('Shtrix-kodlar (har qatorda bitta)'),
        '00777\n00088',
      );
      await tester.tap(find.text('Saqlash').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      final editedPackage = rows(submitted.last['packages']).last;
      expect(editedPackage['id'], 12);
      expect(editedPackage['ratio'], '12');
      expect(editedPackage['barcodes'], ['00777', '00088']);
      expect(rows(editedPackage['prices']).single['price'], '60000.00');
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Qadoqlar va shtrix-kodlar'));
      await tester.tap(find.text('Qadoqlar va shtrix-kodlar'));
      await tester.pumpAndSettle();
      final promote = find.byTooltip('Asosiy qadoq qilish');
      await tester.ensureVisible(promote);
      await tester.tap(promote);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      final swapped = rows(submitted.last['packages']);
      expect(
        swapped.where((package) => package['is_base'] == true).single['id'],
        12,
      );
      expect(swapped.first['ratio'], '1.000');
      expect(swapped.first['barcodes'], ['00777']);
      expect(swapped.last['barcodes'], ['00123', '00999']);
      expect(tester.takeException(), isNull);
    },
  );
}
