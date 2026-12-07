import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_cash_journal.dart';

import 'support/mock_adapter.dart';

void main() {
  Future<Cashier> login(WidgetTester tester, MockAdapter adapter) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final api = PosApi('https://example.com', adapter: adapter);
    final session = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    return session;
  }

  testWidgets(
    'expense journal retries, creates exact payment and cancels detail',
    (tester) async {
      Json? saved;
      var reads = 0;
      var cancelled = false;
      final session = await login(
        tester,
        MockAdapter((request, body) async {
          switch (request.uri.path) {
            case '/api/v1/auth/login/':
              return jsonResponse({
                'access': 'token',
                'user': {
                  'id': 1,
                  'permissions': ['expense.create', 'expense.manage'],
                },
              });
            case '/api/v1/expenses/':
              if (request.method == 'POST') {
                saved = map(jsonDecode(body));
                return jsonResponse({'id': 8}, 201);
              }
              if (reads++ == 0) {
                return jsonResponse({'detail': 'Try again'}, 503);
              }
              return jsonResponse({
                'next': null,
                'results': [
                  if (saved != null)
                    {
                      'id': 8,
                      ...saved!,
                      'category_name': 'Ijara',
                      'status': cancelled ? 'cancelled' : 'active',
                    },
                ],
              });
            case '/api/v1/expense-categories/':
              return jsonResponse([
                {'id': 3, 'name': 'Ijara', 'is_active': true},
              ]);
            case '/api/v1/payment-methods/':
              return jsonResponse([
                {'id': 4, 'name': 'Naqd', 'is_active': true},
              ]);
            case '/api/v1/expenses/8/':
              return jsonResponse({
                'id': 8,
                ...saved!,
                'category_name': 'Ijara',
                'status': cancelled ? 'cancelled' : 'active',
              });
            case '/api/v1/expenses/8/cancel/':
              cancelled = true;
              return jsonResponse({'status': 'cancelled'});
            default:
              throw StateError('Unexpected request: ${request.uri.path}');
          }
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashJournal(
            session: session,
            kind: MobileCashJournalKind.expenses,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xarajat yozish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kategoriya'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ijara').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('To‘lov usuli'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Naqd').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Summa'),
        '50000',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Tavsif'),
        'Sinov ijara',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved?['category'], 3);
      expect(saved?['amount'], '50000.00');
      expect(saved?['payment_method'], 4);
      expect(saved?['shift'], isNull);
      expect(saved?['description'], 'Sinov ijara');
      expect(saved?['expense_date'], isoDate(DateTime.now()));
      await tester.tap(find.text('50 000 so‘m'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xarajatni bekor qilish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bekor qilish'));
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
      expect(find.textContaining('Bekor qilingan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cash operation filters and manual shift create block uncertain resend',
    (tester) async {
      final queries = <Uri>[];
      Json? submitted;
      var posts = 0;
      final session = await login(
        tester,
        MockAdapter((request, body) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse({
              'access': 'token',
              'user': {
                'id': 1,
                'permissions': ['cash.operation', 'expense.manage'],
              },
            });
          }
          if (request.uri.path.endsWith('cash-operations/')) {
            if (request.method == 'POST') {
              submitted = map(jsonDecode(body));
              posts++;
              return jsonResponse({'detail': 'Unavailable'}, 503);
            }
            queries.add(request.uri);
            return jsonResponse({'results': [], 'next': null});
          }
          throw StateError('Unexpected request: ${request.uri.path}');
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashJournal(
            session: session,
            kind: MobileCashJournalKind.operations,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filtrlar'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Smena ID'),
        '7',
      );
      await tester.tap(find.byType(DropdownButtonFormField<Object>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kassadan chiqim').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qo‘llash'));
      await tester.pumpAndSettle();
      expect(queries.last.queryParameters['shift'], '7');
      expect(queries.last.queryParameters['type'], 'out');
      await tester.tap(find.text('Yangi amaliyot'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Summa'),
        '1000,50',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Ochiq smena ID'),
        '7',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Sabab'),
        'Mayda pul',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(submitted, {
        'amount': '1000.50',
        'shift': 7,
        'type': 'in',
        'reason': 'Mayda pul',
      });
      expect(posts, 1);
      await tester.tap(find.text('Ro‘yxatni tekshirish'));
      await tester.pumpAndSettle();
      expect(posts, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('forbidden journal performs no requests', (tester) async {
    var requests = 0;
    final session = await login(
      tester,
      MockAdapter((request, _) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'token',
            'user': {
              'id': 1,
              'permissions': ['report.sales'],
            },
          });
        }
        requests++;
        return jsonResponse([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MobileCashJournal(
          session: session,
          kind: MobileCashJournalKind.expenses,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.text('Xarajat yozish'), findsNothing);
    expect(find.text('Bu bo‘lim uchun ruxsat yo‘q.'), findsOneWidget);
  });
}
