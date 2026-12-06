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
    'inventory creates with category and responsible then starts and cancels',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      Json? created;
      var status = 'draft';
      Json document() => {
        'id': 1,
        'number': 'I-000001',
        'status': status,
        'category_name': 'Sut mahsulotlari',
        'responsible_user_name': 'Ali',
        'items_count': 0,
        'note': 'Nazorat',
        'shortage_amount': '0',
        'surplus_amount': '0',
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
                  'full_name': 'Owner',
                  'permissions': ['inventory.manage', 'product.view'],
                },
              });
            case '/api/v1/categories/':
              return jsonResponse([
                {'id': 7, 'name': 'Sut mahsulotlari'},
              ]);
            case '/api/v1/users/cashiers/':
              return jsonResponse([
                {'id': 2, 'full_name': 'Ali'},
              ]);
            case '/api/v1/inventories/':
              expect(request.method, 'POST');
              created = map(jsonDecode(body));
              return jsonResponse(document(), 201);
            case '/api/v1/inventories/1/':
              return jsonResponse(document());
            case '/api/v1/inventories/1/items/':
              return jsonResponse({'results': [], 'next': null});
            case '/api/v1/inventories/1/start/':
              status = 'counting';
              return jsonResponse(document());
            case '/api/v1/inventories/1/cancel/':
              status = 'cancelled';
              return jsonResponse(document());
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
                    StoreOperations(session).inventory(context, null),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kategoriya · Barcha tovarlar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sut mahsulotlari'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Javobgar · Owner'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ali'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Izoh'),
        'Nazorat',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(created, {
        'category': 7,
        'responsible_user': 2,
        'note': 'Nazorat',
      });
      expect(find.text('Qoralama'), findsOneWidget);
      await tester.tap(find.text('Boshlash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Sanalmoqda'), findsOneWidget);
      await tester.tap(find.text('Inventarizatsiyani bekor qilish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Bekor qilingan'), findsOneWidget);
      expect(find.text('Yakunlash'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'inventory retries load, preserves rejected count, clears nullable count and completes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      var status = 'counting';
      var failedLoad = false;
      Object? actual = '5.000';
      final counts = <Json>[];
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, body) async {
          switch (request.uri.path) {
            case '/api/v1/auth/login/':
              return jsonResponse({
                'access': 'token',
                'user': {
                  'id': 1,
                  'permissions': ['inventory.manage'],
                },
              });
            case '/api/v1/inventories/1/':
              return jsonResponse({
                'id': 1,
                'number': 'I-000001',
                'status': status,
                'responsible_user_name': 'Owner',
                'items_count': 1,
                'shortage_amount': '9000',
                'surplus_amount': '0',
              });
            case '/api/v1/inventories/1/items/':
              if (request.method == 'POST') {
                final count = map((jsonDecode(body) as List).single);
                counts.add(count);
                if (counts.length == 1) {
                  return jsonResponse({'detail': 'Sanashni tekshiring'}, 400);
                }
                actual = count['actual_quantity'];
              } else if (!failedLoad) {
                failedLoad = true;
                return jsonResponse({'detail': 'Connection interrupted'}, 503);
              }
              return jsonResponse({
                'results': [
                  {
                    'id': 5,
                    'product_name': 'Sut',
                    'expected_quantity': '7.000',
                    'actual_quantity': actual,
                    'difference': actual == null ? null : '-1.000',
                    'cost_price': '9000',
                    'difference_amount': '-9000',
                    'batch': 9,
                    'batch_expiry': '2027-01-01',
                  },
                ],
                'next': null,
              });
            case '/api/v1/inventories/1/complete/':
              status = 'completed';
              return jsonResponse({'id': 1, 'status': status});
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
                    StoreOperations(session).inventory(context, {'id': 1}),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tannarx'), findsNothing);
      await tester.tap(find.text('Sut'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Sanalgan miqdor'),
        '6',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Sanashni tekshiring'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '6'), findsOneWidget);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(counts.last, {'id': 5, 'actual_quantity': '6'});
      expect(find.textContaining('Sanaldi: 6'), findsOneWidget);
      await tester.tap(find.text('Sut'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Sanalgan miqdor'),
        '',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(counts.last, {'id': 5, 'actual_quantity': null});
      expect(find.textContaining('Sanaldi: —'), findsOneWidget);
      await tester.tap(find.text('Yakunlash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tasdiqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Yakunlangan'), findsOneWidget);
      expect(find.text('Inventarizatsiyani bekor qilish'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
