import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_system.dart';

import 'support/mock_adapter.dart';

void main() {
  Future<Cashier> session(WidgetTester tester, MockAdapter adapter) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final api = PosApi('https://example.com', adapter: adapter);
    final cashier = Cashier(
      await SharedPreferences.getInstance(),
      apiFactory: (_) => api,
    );
    addTearDown(cashier.dispose);
    await tester.runAsync(
      () => cashier.signIn('owner', 'password', allowManagement: true),
    );
    return cashier;
  }

  Object login(List<String> permissions) => {
    'access': 'token',
    'user': {
      'id': 1,
      'permissions': ['report.stock', ...permissions],
      'max_discount_percent': '20',
    },
  };

  testWidgets(
    'store settings preserve input after failure and patch all editable fields',
    (tester) async {
      var submissions = 0;
      Map<String, dynamic>? saved;
      final store = {
        'name': 'Baraka',
        'legal_name': 'Baraka LLC',
        'inn': '',
        'phone': '',
        'address': '',
        'receipt_header': '',
        'receipt_footer': 'Rahmat',
        'is_vat_payer': false,
        'expiry_warning_days': 30,
        'debt_reminder_days_before': 1,
        'overdue_reminder_interval_days': 3,
      };
      final cashier = await session(
        tester,
        MockAdapter((request, body) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(login(['settings.manage']));
          }
          expect(request.path, 'settings/');
          if (request.method == 'PATCH') {
            submissions++;
            saved = jsonDecode(body) as Map<String, dynamic>;
            return submissions == 1
                ? jsonResponse({'detail': 'Unavailable'}, 503)
                : jsonResponse(saved);
          }
          return jsonResponse(store);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileSystem(session: cashier, kind: MobileSystemKind.settings),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Do‘kon nomi'),
        'Baraka Market',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Server xatosi (503).'), findsOneWidget);
      expect(find.text('Baraka Market'), findsOneWidget);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved?['name'], 'Baraka Market');
      expect(saved?['expiry_warning_days'], 30);
      expect(saved?['is_vat_payer'], false);
      expect(cashier.store['name'], 'Baraka Market');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'role editor delegates selected permissions and retains data after rejection',
    (tester) async {
      Map<String, dynamic>? saved;
      final cashier = await session(
        tester,
        MockAdapter((request, body) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(
              login(['user.manage', 'role.manage', 'sale.create']),
            );
          }
          if (request.path == 'permissions/') {
            return jsonResponse([
              {
                'id': 1,
                'code': 'sale.create',
                'name': 'Sotuv yaratish',
                'group': 'Sotuv',
              },
              {
                'id': 2,
                'code': 'settings.manage',
                'name': 'Sozlamalar',
                'group': 'Tizim',
              },
            ]);
          }
          if (request.path == 'roles/' && request.method == 'POST') {
            saved = jsonDecode(body) as Map<String, dynamic>;
            return jsonResponse({'id': 3, ...saved!}, 201);
          }
          expect(request.path, 'roles/');
          return jsonResponse([]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileSystem(session: cashier, kind: MobileSystemKind.roles),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Rol nomi'),
        'Kassir 2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Maksimal chegirma, %'),
        '21',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(
        find.text('Chegirma chegarasi sizning ruxsatingizdan oshmasin.'),
        findsOneWidget,
      );
      expect(saved, isNull);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Maksimal chegirma, %'),
        '5',
      );
      await tester.ensureVisible(find.text('Sotuv yaratish'));
      await tester.tap(find.text('Sotuv yaratish'));
      await tester.pumpAndSettle();
      final forbidden = tester.widget<CheckboxListTile>(
        find.ancestor(
          of: find.text('Sozlamalar'),
          matching: find.byType(CheckboxListTile),
        ),
      );
      expect(forbidden.onChanged, isNull);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved, {
        'name': 'Kassir 2',
        'max_discount_percent': '5.00',
        'permissions': ['sale.create'],
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'user edit sends role and active state while preserving password and PIN',
    (tester) async {
      Map<String, dynamic>? saved;
      final user = {
        'id': 7,
        'username': 'cashier',
        'full_name': 'Vali',
        'phone': '',
        'role': 2,
        'role_name': 'Kassir',
        'is_active': true,
      };
      final cashier = await session(
        tester,
        MockAdapter((request, body) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(login(['user.manage']));
          }
          if (request.path == 'roles/') {
            return jsonResponse([
              {'id': 2, 'name': 'Kassir'},
            ]);
          }
          if (request.path == 'users/') {
            return jsonResponse({
              'results': [user],
              'next': null,
            });
          }
          expect(request.path, 'users/7/');
          if (request.method == 'PATCH') {
            saved = jsonDecode(body) as Map<String, dynamic>;
            return jsonResponse({...user, ...saved!});
          }
          return jsonResponse(user);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileSystem(session: cashier, kind: MobileSystemKind.users),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('cashier'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'F.I.Sh.'),
        'Vali Aliyev',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved?['full_name'], 'Vali Aliyev');
      expect(saved?['role'], 2);
      expect(saved?.containsKey('password'), false);
      expect(saved?.containsKey('pin'), false);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('roles deny requests without user manage', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cashier = Cashier(await SharedPreferences.getInstance());
    addTearDown(cashier.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MobileSystem(session: cashier, kind: MobileSystemKind.roles),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ushbu bo‘limga ruxsatingiz yo‘q.'), findsOneWidget);
    expect(find.text('Yangi'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'custom role deletion requires confirmation and uses delete contract',
    (tester) async {
      var deleted = false;
      final cashier = await session(
        tester,
        MockAdapter((request, _) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(login(['user.manage', 'role.manage']));
          }
          if (request.path == 'permissions/') return jsonResponse([]);
          final role = {
            'id': 8,
            'name': 'Vaqtincha',
            'max_discount_percent': '0',
            'permissions': [],
            'is_system': false,
          };
          if (request.path == 'roles/8/') {
            if (request.method == 'DELETE') {
              deleted = true;
              return jsonResponse(null, 204);
            }
            return jsonResponse(role);
          }
          expect(request.path, 'roles/');
          return jsonResponse(deleted ? [] : [role]);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileSystem(session: cashier, kind: MobileSystemKind.roles),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vaqtincha'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Rolni o‘chirish'));
      await tester.tap(find.text('Rolni o‘chirish'));
      await tester.pumpAndSettle();
      expect(deleted, false);
      await tester.tap(find.text('O‘chirish'));
      await tester.pumpAndSettle();
      expect(deleted, true);
      expect(find.text('Ro‘yxat bo‘sh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
