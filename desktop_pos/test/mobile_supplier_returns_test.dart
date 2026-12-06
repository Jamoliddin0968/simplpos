import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_supplier_returns.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'supplier return create preserves input on validation failure and completes selected batch',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var posts = 0;
      Json? payload;
      var status = 'draft';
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
                    'product.view',
                    'report.stock',
                    'supplier.return',
                  ],
                },
              });
            case '/api/v1/suppliers/':
              return jsonResponse([
                {'id': 2, 'name': 'Nestle'},
              ]);
            case '/api/v1/products/':
              expect(request.uri.queryParameters['in_stock'], 'true');
              return jsonResponse([
                {'id': 3, 'name': 'Sut'},
              ]);
            case '/api/v1/batches/':
              expect(request.uri.queryParameters['product'], '3');
              expect(request.uri.queryParameters['available'], 'true');
              return jsonResponse([
                {'id': 4, 'batch_number': 'P-4', 'remaining_quantity': '8'},
              ]);
            case '/api/v1/supplier-returns/':
              posts++;
              payload = map(jsonDecode(body));
              if (posts == 1) {
                return jsonResponse({'detail': 'Qayta tekshiring'}, 400);
              }
              return jsonResponse({'id': 7}, 201);
            case '/api/v1/supplier-returns/7/complete/':
              status = 'completed';
              return jsonResponse({'id': 7});
            case '/api/v1/supplier-returns/7/':
              return jsonResponse({
                'id': 7,
                'number': 'SR-7',
                'supplier': 2,
                'supplier_name': 'Nestle',
                'purchase': null,
                'status': status,
                'total_amount': '3000',
                'reason': payload?['reason'],
                'items': [
                  {
                    'product': 3,
                    'product_name': 'Sut',
                    'batch': 4,
                    'base_quantity': '0.5',
                    'total': '3000',
                  },
                ],
              });
            default:
              throw StateError('Unexpected ${request.uri}');
          }
        }),
      );
      final session = Cashier(prefs, apiFactory: (_) => api);
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'pass', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showMobileSupplierReturn(context, session),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ta’minotchi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nestle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tovar qo‘shish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sut'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('P-4'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '0.5');
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qoralamani saqlash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Qayta tekshiring'), findsOneWidget);
      expect(find.text('Sut'), findsOneWidget);
      await tester.tap(find.text('Qoralamani saqlash'));
      await tester.pumpAndSettle();
      expect(payload, {
        'supplier': 2,
        'purchase': null,
        'reason': '',
        'items': [
          {'product': 3, 'batch': 4, 'base_quantity': '0.5'},
        ],
      });
      await tester.ensureVisible(find.text('Qaytarishni yakunlash'));
      await tester.tap(find.text('Qaytarishni yakunlash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yakunlash'));
      await tester.pumpAndSettle();
      expect(status, 'completed');
      expect(find.text('Qoralamani tahrirlash'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'draft edit blocks duplicate save after ambiguous response and can cancel current draft',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var saves = 0;
      var cancelled = false;
      final doc = <String, dynamic>{
        'id': 8,
        'number': 'SR-8',
        'supplier': 2,
        'supplier_name': 'Nestle',
        'status': 'draft',
        'reason': 'old',
        'items': [
          {
            'product': 3,
            'product_name': 'Sut',
            'batch': 4,
            'base_quantity': '1',
          },
        ],
      };
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, body) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['purchase.create', 'supplier.return'],
              },
            });
          }
          if (request.method == 'PATCH') {
            saves++;
            return jsonResponse({'detail': 'Unavailable'}, 503);
          }
          if (request.uri.path.endsWith('cancel/')) {
            cancelled = true;
            doc['status'] = 'cancelled';
            return jsonResponse(doc);
          }
          return jsonResponse(doc);
        }),
      );
      final session = Cashier(prefs, apiFactory: (_) => api);
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('owner', 'pass', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(home: MobileSupplierReturn(session: session, id: 8)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qoralamani tahrirlash'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'damaged');
      await tester.tap(find.text('Qoralamani saqlash'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(find.textContaining('Qayta saqlashdan oldin'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Qoralamani saqlash'),
            )
            .onPressed,
        isNull,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qoralamani bekor qilish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bekor qilish'));
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
      expect(find.text('Qoralamani tahrirlash'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
