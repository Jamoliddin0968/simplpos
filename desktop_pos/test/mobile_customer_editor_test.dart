import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/mobile_customer_editor.dart';

import 'support/mock_adapter.dart';

void main() {
  testWidgets('owner creates a customer with credit terms on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 694);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Json? data;
    final api = PosApi(
      'https://example.com',
      adapter: MockAdapter((request, body) async {
        if (request.uri.path.endsWith('auth/login/')) {
          return jsonResponse({
            'access': 'test',
            'user': {
              'id': 4,
              'permissions': ['product.view', 'customer.manage'],
            },
          });
        }
        if (request.uri.path.endsWith('price-types/')) {
          return jsonResponse([
            {'id': 2, 'name': 'Ulgurji'},
          ]);
        }
        if (request.uri.path.endsWith('customers/') &&
            request.method == 'POST') {
          data = map(jsonDecode(body));
          return jsonResponse({'id': 4}, 201);
        }
        throw StateError('Unexpected request: ${request.uri.path}');
      }),
    );
    final session = Cashier(prefs, apiFactory: (_) => api);
    addTearDown(session.dispose);
    await tester.runAsync(
      () => session.signIn('owner', 'password', allowManagement: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showMobileCustomerEditor(context, session),
              child: const Text('Mijoz qo‘shish'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mijoz qo‘shish'));
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('F.I.Sh.', 'Ali Vali'),
      ('Telefon', '+998901234567'),
      ('Qarz limiti', '125000.50'),
      ('Nasiya muddati (kun)', '7'),
    ]) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.scrollUntilVisible(
        field,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, value);
      await tester.pumpAndSettle();
    }
    final priceType = find.text('Narx turi');
    await tester.scrollUntilVisible(
      priceType,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(DropdownButtonFormField<Object>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ulgurji').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saqlash'));
    await tester.pumpAndSettle();
    expect(data?['full_name'], 'Ali Vali');
    expect(data?['phone'], '+998901234567');
    expect(data?['default_debt_days'], 7);
    expect(data?['debt_limit'], '125000.50');
    expect(data?['price_type'], 2);
    expect(tester.takeException(), isNull);
  });
}
