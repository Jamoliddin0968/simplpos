import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_references.dart';

import 'support/mock_adapter.dart';

void main() {
  Future<Cashier> session(
    WidgetTester tester,
    List<String> permissions,
    MockAdapter adapter,
  ) async {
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
    },
  };

  testWidgets(
    'price type checks ambiguous creation before allowing default edit',
    (tester) async {
      var creates = 0;
      Map<String, dynamic>? changed;
      var records = <Map<String, dynamic>>[];
      final cashier = await session(
        tester,
        ['product.view', 'category.manage'],
        MockAdapter((request, body) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(login(['product.view', 'category.manage']));
          }
          if (request.path == 'price-types/') {
            if (request.method == 'POST') {
              creates++;
              records = [
                {'id': 6, ...jsonDecode(body) as Map<String, dynamic>},
              ];
              return jsonResponse({'detail': 'Unavailable'}, 503);
            }
            return jsonResponse(records);
          }
          expect(request.path, 'price-types/6/');
          if (request.method == 'PATCH') {
            changed = jsonDecode(body) as Map<String, dynamic>;
            records = [
              {'id': 6, ...changed!},
            ];
          }
          return jsonResponse(records.single);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReferences(
            session: cashier,
            kind: MobileReferenceKind.priceTypes,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Optom',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Ro‘yxatni tekshirish'), findsOneWidget);
      await tester.tap(find.text('Ro‘yxatni tekshirish'));
      await tester.pumpAndSettle();
      expect(creates, 1);
      await tester.tap(find.text('Optom'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(changed, {'name': 'Optom', 'is_default': true});
      expect(find.text('Standart narx turi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unit CRUD preserves rejected input and protected delete can recover',
    (tester) async {
      var submissions = 0;
      var deletes = 0;
      Map<String, dynamic>? saved;
      var records = <Map<String, dynamic>>[];
      final cashier = await session(
        tester,
        ['product.view', 'category.manage'],
        MockAdapter((request, body) async {
          if (request.path == 'auth/login/') {
            return jsonResponse(login(['product.view', 'category.manage']));
          }
          if (request.path == 'units/') {
            if (request.method == 'POST') {
              submissions++;
              saved = jsonDecode(body) as Map<String, dynamic>;
              if (submissions == 1) {
                return jsonResponse({
                  'name': ['Bu nom mavjud.'],
                }, 400);
              }
              records = [
                {'id': 7, ...saved!},
              ];
              return jsonResponse(records.single, 201);
            }
            return jsonResponse(records);
          }
          expect(request.path, 'units/7/');
          if (request.method == 'DELETE') {
            deletes++;
            if (deletes == 1) {
              return jsonResponse({
                'detail': 'Birlik mahsulotda ishlatilmoqda.',
              }, 400);
            }
            records.clear();
            return jsonResponse(null, 204);
          }
          if (request.method == 'PATCH') {
            saved = jsonDecode(body) as Map<String, dynamic>;
            records = [
              {'id': 7, ...saved!},
            ];
          }
          return jsonResponse(records.single);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReferences(
            session: cashier,
            kind: MobileReferenceKind.units,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yangi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Litr',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Qisqa nomi'),
        'l',
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(find.text('Bu nom mavjud.'), findsOneWidget);
      expect(find.text('Litr'), findsOneWidget);
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved, {
        'name': 'Litr',
        'short_name': 'l',
        'allow_fraction': true,
      });
      await tester.tap(find.text('Litr'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nomi'),
        'Litr yangi',
      );
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(saved?['name'], 'Litr yangi');
      await tester.tap(find.text('Litr yangi'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('O‘chirish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('O‘chirish'));
      await tester.pumpAndSettle();
      expect(find.text('Birlik mahsulotda ishlatilmoqda.'), findsOneWidget);
      await tester.tap(find.byTooltip('O‘chirish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('O‘chirish'));
      await tester.pumpAndSettle();
      expect(find.text('Ro‘yxat bo‘sh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('category parent picker excludes itself and descendants', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    final categories = [
      {'id': 1, 'name': 'Ichimliklar', 'is_active': true, 'parent': null},
      {'id': 2, 'name': 'Suv', 'is_active': true, 'parent': 1},
      {'id': 3, 'name': 'Gazli suv', 'is_active': true, 'parent': 2},
      {'id': 4, 'name': 'Oziq-ovqat', 'is_active': true, 'parent': null},
    ];
    final cashier = await session(
      tester,
      ['product.view', 'category.manage'],
      MockAdapter((request, body) async {
        if (request.path == 'auth/login/') {
          return jsonResponse(login(['product.view', 'category.manage']));
        }
        if (request.path == 'categories/') return jsonResponse(categories);
        expect(request.path, 'categories/1/');
        if (request.method == 'PATCH') {
          saved = jsonDecode(body) as Map<String, dynamic>;
        }
        return jsonResponse(categories.first);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MobileReferences(
          session: cashier,
          kind: MobileReferenceKind.categories,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ichimliklar'));
    await tester.pumpAndSettle();
    final dropdown = tester.widget<DropdownButtonFormField<Object>>(
      find.byType(DropdownButtonFormField<Object>),
    );
    expect(dropdown.initialValue, 0);
    await tester.tap(find.text('Yuqori daraja'));
    await tester.pumpAndSettle();
    expect(find.text('Suv'), findsNothing);
    expect(find.text('Gazli suv'), findsNothing);
    await tester.tap(find.text('Oziq-ovqat').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(saved, {'name': 'Ichimliklar', 'parent': 4, 'is_active': true});
    expect(tester.takeException(), isNull);
  });

  testWidgets('scale format validates locally and preserves zero prefix', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    final cashier = await session(
      tester,
      ['product.view', 'settings.manage'],
      MockAdapter((request, body) async {
        if (request.path == 'auth/login/') {
          return jsonResponse(login(['product.view', 'settings.manage']));
        }
        expect(request.path, 'scale-formats/');
        if (request.method == 'POST') {
          saved = jsonDecode(body) as Map<String, dynamic>;
          return jsonResponse({'id': 3, ...saved!}, 201);
        }
        return jsonResponse([]);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MobileReferences(
          session: cashier,
          kind: MobileReferenceKind.scaleFormats,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yangi'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Prefiks'), 'x');
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(
      find.text('Prefiks 1–3 raqamdan iborat bo‘lishi kerak.'),
      findsOneWidget,
    );
    expect(find.text('Ro‘yxatni tekshirish'), findsNothing);
    expect(saved, isNull);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Prefiks'),
      '021',
    );
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(saved, {
      'prefix': '021',
      'plu_length': 5,
      'value_length': 5,
      'divisor': 1000,
      'value_type': 'weight',
      'is_active': true,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'read permission precedes requests and scale write permission hides mutation',
    (tester) async {
      var calls = 0;
      var readAllowed = false;
      final cashier = await session(
        tester,
        [],
        MockAdapter((request, _) async {
          if (request.path == 'auth/login/') return jsonResponse(login([]));
          calls++;
          if (readAllowed) return jsonResponse([]);
          throw StateError('Forbidden request');
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReferences(
            session: cashier,
            kind: MobileReferenceKind.units,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ushbu bo‘limga ruxsatingiz yo‘q.'), findsOneWidget);
      expect(calls, 0);
      cashier.user = {
        'permissions': ['product.view', 'category.manage'],
      };
      readAllowed = true;
      await tester.pumpWidget(const SizedBox.shrink());
      // A product viewer can read scale formats, while category management does not grant scale edits.
      await tester.pumpWidget(
        MaterialApp(
          home: MobileReferences(
            session: cashier,
            kind: MobileReferenceKind.scaleFormats,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Yangi'), findsNothing);
      expect(find.text('Ro‘yxat bo‘sh'), findsOneWidget);
      expect(calls, 1);
    },
  );
}
