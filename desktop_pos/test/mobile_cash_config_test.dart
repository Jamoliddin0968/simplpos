import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_cash_config.dart';

import 'support/mock_adapter.dart';

void main() {
  Future<Cashier> session(WidgetTester tester, MockAdapter adapter) async {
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

  Object login(List<String> permissions) => {
    'access': 'token',
    'user': {
      'id': 1,
      'permissions': ['report.stock', ...permissions],
    },
  };

  testWidgets(
    'payment method edit preserves input after rejection and refreshes cashier methods',
    (tester) async {
      var methods = <Json>[
        {
          'id': 4,
          'name': 'Uzcard',
          'type': 'card',
          'is_active': true,
          'requires_reference': false,
        },
      ];
      var saves = 0;
      var deletes = 0;
      Json? saved;
      final owner = await session(
        tester,
        MockAdapter((request, body) async {
          switch (request.uri.path) {
            case '/api/v1/auth/login/':
              return jsonResponse(login(['cashbox.manage']));
            case '/api/v1/payment-methods/':
              return jsonResponse(methods);
            case '/api/v1/payment-methods/4/':
              if (request.method == 'DELETE') {
                deletes++;
                if (deletes == 1) {
                  return jsonResponse({
                    'detail': 'Oflayn smenada ishlatilmoqda',
                  }, 400);
                }
                methods.clear();
                return ResponseBody.fromString('', 204);
              }
              saves++;
              saved = map(jsonDecode(body));
              if (saves == 1) {
                return jsonResponse({
                  'name': ['Takrorlangan nom'],
                }, 400);
              }
              methods = [
                {...methods.single, ...saved!},
              ];
              return jsonResponse(methods.single);
            default:
              throw StateError('${request.method} ${request.uri}');
          }
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashConfig(
            session: owner,
            kind: MobileCashConfigKind.methods,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uzcard'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Uzcard POS',
      );
      await tester.tap(find.text('Tranzaksiya raqami talab qilinadi'));
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Takrorlangan nom'), findsOneWidget);
      expect(find.text('Uzcard POS'), findsOneWidget);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved, {
        'name': 'Uzcard POS',
        'type': 'card',
        'requires_reference': true,
        'is_active': true,
      });
      expect(owner.methods.single['name'], 'Uzcard POS');
      await tester.tap(find.text('Uzcard POS'));
      await tester.pumpAndSettle();
      for (var index = 0; index < 2; index++) {
        await tester.tap(find.text('O‘chirish'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('O‘chirish').last);
        await tester.pumpAndSettle();
        if (index == 0) {
          expect(find.text('Oflayn smenada ishlatilmoqda'), findsOneWidget);
        }
      }
      expect(deletes, 2);
      expect(owner.methods, isEmpty);
      expect(find.text('Ro‘yxat bo‘sh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cash register checks read permission before loading and hides writes for viewers',
    (tester) async {
      var reads = 0;
      final viewer = await session(
        tester,
        MockAdapter((request, _) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse(login([]));
          }
          reads++;
          return jsonResponse([
            {
              'id': 1,
              'name': 'Kassa 1',
              'is_active': true,
              'open_shift': 3,
              'last_z_number': 2,
            },
          ]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashConfig(
            session: viewer,
            kind: MobileCashConfigKind.registers,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(find.text('Ushbu bo‘limga ruxsatingiz yo‘q.'), findsOneWidget);
      viewer.user!['permissions'] = ['shift.open'];
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashConfig(
            session: viewer,
            kind: MobileCashConfigKind.registers,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yangi'), findsNothing);
      await tester.tap(find.text('Kassa 1'));
      await tester.pumpAndSettle();
      expect(find.text('Saqlash'), findsNothing);
      expect(find.text('O‘chirish'), findsNothing);
      expect(find.text('Oxirgi Z №'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'expense category editor excludes own descendants and blocks retry after ambiguous create',
    (tester) async {
      var submissions = 0;
      final owner = await session(
        tester,
        MockAdapter((request, _) async {
          if (request.uri.path.endsWith('auth/login/')) {
            return jsonResponse(login(['expense.create', 'expense.manage']));
          }
          if (request.method == 'POST') {
            submissions++;
            return jsonResponse({'detail': 'Unavailable'}, 503);
          }
          return jsonResponse([
            {'id': 1, 'name': 'Xarajat', 'parent': null, 'is_active': true},
            {'id': 2, 'name': 'Ijara', 'parent': 1, 'is_active': true},
          ]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileCashConfig(
            session: owner,
            kind: MobileCashConfigKind.expenseCategories,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xarajat').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<Object>));
      await tester.pumpAndSettle();
      expect(find.text('Ijara'), findsNothing);
      await tester.tap(find.text('Ota kategoriya yo‘q').last);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Transport',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Ro‘yxatga qaytish'), findsOneWidget);
      await tester.tap(find.text('Ro‘yxatga qaytish'));
      await tester.pumpAndSettle();
      expect(submissions, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
