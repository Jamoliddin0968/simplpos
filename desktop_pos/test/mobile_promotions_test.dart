import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_promotions.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets(
    'promotion threshold edit keeps input after 400 and confirms delete',
    (tester) async {
      tester.view.physicalSize = const Size(320, 694);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      var failedList = false;
      var saves = 0;
      var deleted = false;
      Json? saved;
      var document = <String, dynamic>{
        'id': 5,
        'name': 'Yozgi aksiya',
        'type': 'percent',
        'value': '10.00',
        'starts_at': '2026-12-01T03:00:00Z',
        'ends_at': null,
        'priority': 4,
        'is_active': true,
        'items': [
          {
            'product': 7,
            'product_name': 'Sut',
            'category': null,
            'quantity': null,
          },
        ],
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
                  'permissions': ['product.view', 'promotion.manage'],
                },
              });
            case '/api/v1/promotions/':
              if (!failedList) {
                failedList = true;
                return jsonResponse({'detail': 'Unavailable'}, 503);
              }
              return jsonResponse({
                'results': deleted ? [] : [document],
                'next': null,
              });
            case '/api/v1/promotions/5/':
              if (request.method == 'PATCH') {
                saves++;
                saved = map(jsonDecode(body));
                if (saves == 1) {
                  return jsonResponse({
                    'name': ['Sinov xatosi'],
                  }, 400);
                }
                document = {...document, ...saved!};
              }
              if (request.method == 'DELETE') {
                deleted = true;
                return jsonResponse(null, 204);
              }
              return jsonResponse(document);
            default:
              throw StateError(
                'Unexpected request ${request.method} ${request.uri}',
              );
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
        MaterialApp(home: MobilePromotions(session: session)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yozgi aksiya'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Aksiya turi'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chek summasiga chegirma').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Yangi aksiya',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Chek chegirmasi foizi, %'),
        '15',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, 'Chek summasi kamida'),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Chek summasi kamida'),
        '100000',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(
        find.widgetWithText(TextFormField, 'Yangi aksiya'),
        findsOneWidget,
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saves, 2);
      expect(saved?['type'], 'receipt_threshold');
      expect(saved?['value'], '15.00');
      expect(saved?['min_receipt_amount'], '100000.00');
      expect(saved?['items'], isEmpty);
      expect(
        DateTime.parse(saved!['starts_at'] as String),
        DateTime.parse('2026-12-01T03:00:00Z'),
      );
      expect(saved?['ends_at'], isNull);
      expect(saved?['priority'], 4);
      await tester.tap(find.widgetWithText(ListTile, 'Yangi aksiya'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Aksiyani o‘chirish'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Aksiyani o‘chirish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('O‘chirish'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
      expect(find.text('Aksiyalar yo‘q'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('new bundle selects product and blocks uncertain duplicate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    Json? saved;
    var submissions = 0;
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, body) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['product.view', 'promotion.manage'],
            },
          });
        }
        if (request.uri.path.endsWith('products/')) {
          return jsonResponse({
            'results': [
              {'id': 7, 'name': 'Sut'},
            ],
            'next': null,
          });
        }
        if (request.uri.path.endsWith('promotions/')) {
          if (request.method == 'POST') {
            submissions++;
            saved = map(jsonDecode(body));
            return jsonResponse({'detail': 'Unavailable'}, 503);
          }
          return jsonResponse({'results': [], 'next': null});
        }
        throw StateError('Unexpected request ${request.uri}');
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
      MaterialApp(home: MobilePromotions(session: session)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yangi aksiya'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nomi'),
      'Sut komplekti',
    );
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Aksiya turi'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Komplekt narx').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Komplekt narxi, so‘m'),
      '22000',
    );
    await tester.scrollUntilVisible(
      find.text('Komplektga tovar qo‘shish'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Komplektga tovar qo‘shish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sut'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sut'));
    await tester.tap(find.text('Sut'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Miqdor'), '2');
    await tester.tap(find.text('Saqlash').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(submissions, 1);
    expect(saved?['items'], [
      {'product': 7, 'category': null, 'quantity': '2.000'},
    ]);
    expect(saved?['value'], '22000.00');
    expect(saved?['buy_quantity'], isNull);
    expect(find.text('Ro‘yxatni tekshirish'), findsOneWidget);
    expect(find.text('Saqlash'), findsNothing);
    await tester.tap(find.text('Ro‘yxatni tekshirish'));
    await tester.pumpAndSettle();
    expect(submissions, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'viewer reads promotions and forbidden account makes no requests',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var reads = 0;
      final api = PosApi(
        'https://example.com',
        adapter: MockAdapter((request, _) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['product.view'],
              },
            });
          }
          reads++;
          final doc = {
            'id': 5,
            'name': 'Aksiya',
            'type': 'percent',
            'value': '10',
            'is_active': true,
            'items': [],
          };
          return jsonResponse(
            request.uri.path.endsWith('/5/')
                ? doc
                : {
                    'results': [doc],
                    'next': null,
                  },
          );
        }),
      );
      final session = Cashier(
        await SharedPreferences.getInstance(),
        apiFactory: (_) => api,
      );
      addTearDown(session.dispose);
      await tester.runAsync(
        () => session.signIn('viewer', 'password', allowManagement: true),
      );
      await tester.pumpWidget(
        MaterialApp(home: MobilePromotions(session: session)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yangi aksiya'), findsNothing);
      await tester.tap(find.text('Aksiya'));
      await tester.pumpAndSettle();
      expect(find.text('Saqlash'), findsNothing);
      expect(find.text('Aksiyani o‘chirish'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      session.user = {'permissions': <String>[]};
      final prior = reads;
      await tester.pumpWidget(
        MaterialApp(home: MobilePromotions(session: session)),
      );
      await tester.pumpAndSettle();
      expect(reads, prior);
      expect(find.text('Aksiyalar uchun ruxsat yo‘q.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
