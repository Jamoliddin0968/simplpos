import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/features/offline/offline_screen.dart';
import 'package:simplpos_cashier/features/offline/offline_store.dart';

class ReauthenticationApi extends PosApi {
  ReauthenticationApi({this.reject = false, this.user = 4})
    : super('https://test.example/api/v1/');
  bool reject;
  int user;
  int uploads = 0;

  @override
  Future<Json> login(String username, String password) async => {'id': user};

  @override
  Future<Json> post(String path, Json body) async {
    uploads++;
    if (reject) throw const PosError('Sessiya tugadi.', status: 401);
    return {'number': 'S-1'};
  }
}

void main() {
  testWidgets(
    'offline final 401 asks the same cashier and retains outbox on cancelled login',
    (tester) async {
      final store = OfflineStore(NativeDatabase.memory());
      addTearDown(store.close);
      final lease = await store.prepare('https://test.example/api/v1/', 4, 12);
      final now = DateTime.now().toUtc();
      await store.activate(lease, {
        'id': lease['id'],
        'shift_id': 12,
        'accepted': 0,
        'server_time': now.toIso8601String(),
        'expires_at': now.add(const Duration(hours: 1)).toIso8601String(),
        'catalog': [
          {
            'package_id': 11,
            'product_id': 7,
            'name': 'Sut',
            'package': 'dona',
            'barcodes': [],
            'price': '11000',
            'ratio': '1.000',
          },
        ],
        'methods': [
          {'id': 1, 'type': 'cash', 'name': 'Naqd'},
        ],
        'stock': {'7': '10.000'},
      });
      await store.record({'11': 1}, 1, '');
      final expired = ReauthenticationApi(reject: true);
      final renewed = <ReauthenticationApi>[];
      var rejectRenewed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: OfflineScreen(
            session: expired,
            cashier: 4,
            shift: 12,
            store: store,
            apiFactory: (_) {
              final api = ReauthenticationApi(
                user: renewed.isEmpty ? 99 : 4,
                reject: rejectRenewed,
              );
              renewed.add(api);
              return api;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sut · dona'));
      await tester.pumpAndSettle();
      final payment = find.text('Naqd sotuvni saqlash');
      expect(payment.hitTestable(), findsOneWidget);
      expect(find.text('Jami: 11 000 so‘m'), findsOneWidget);
      await tester.tap(find.byTooltip('Kamaytirish'));
      await tester.pumpAndSettle();
      expect(payment, findsNothing);
      await tester.tap(find.byTooltip('Sotuvlarni yuborish'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sotuvlarni yuborish uchun kiring'), findsOneWidget);
      await tester.tap(find.text('Bekor'));
      await tester.pumpAndSettle();
      expect(await store.pending(), hasLength(1));
      await tester.tap(find.byTooltip('Sotuvlarni yuborish'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Kirish'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Smenani ochgan kassir bilan kiring.'), findsOneWidget);
      expect(await store.pending(), hasLength(1));
      await tester.tap(find.text('Kirish'));
      await tester.pumpAndSettle();
      expect(await store.pending(), isEmpty);
      expect(expired.uploads, 1);
      expect(renewed.last.uploads, 1);
      await store.record({'11': 1}, 1, '');
      renewed.last.reject = true;
      rejectRenewed = true;
      await tester.tap(find.byTooltip('Sotuvlarni yuborish'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Kirish'));
      await tester.pumpAndSettle();
      expect(find.text('Sotuvlarni yuborish uchun kiring'), findsNothing);
      expect(await store.pending(), hasLength(1));
      expect(renewed.last.uploads, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );
}
