import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/features/offline/offline_store.dart';

Future<void> activate(OfflineStore store, {bool expired = false}) async {
  final state = await store.prepare('https://test.example/api/v1/', 4, 12);
  final now = DateTime.now().toUtc();
  await store.activate(state, {
    'id': state['id'],
    'shift_id': 12,
    'accepted': 0,
    'server_time': now.toIso8601String(),
    'expires_at': now.add(Duration(hours: expired ? -1 : 1)).toIso8601String(),
    'catalog': [
      {'package_id': 11, 'product_id': 7, 'price': '11000', 'ratio': '1.000'},
      {'package_id': 12, 'product_id': 7, 'price': '22000', 'ratio': '2.000'},
    ],
    'methods': [
      {'id': 1, 'type': 'cash'},
      {'id': 2, 'type': 'card'},
    ],
    'stock': {'7': '10.000'},
  });
}

void main() {
  test(
    'offline stock and outbox survive process restart and rollback overselling',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'offline-store-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = File('${directory.path}/offline.sqlite3');
      var store = OfflineStore(NativeDatabase(path));
      await activate(store);
      await expectLater(
        store.record({'11': 9, '12': 1}, 1, ''),
        throwsA(isA<PosError>()),
      );
      expect(await store.available(), {'7': 10000});
      expect(await store.pending(), isEmpty);
      await store.holdCard({'11': 1}, 2);
      await store.close();
      store = OfflineStore(NativeDatabase(path));
      expect((await store.state())?['draft'], isNotNull);
      await expectLater(
        store.record({'12': 1}, 2, 'APPROVED'),
        throwsA(isA<PosError>()),
      );
      final card = await store.record({'11': 1}, 2, 'APPROVED');
      for (var index = 0; index < 9; index++) {
        await store.record({'11': 1}, 1, '');
      }
      expect(await store.available(), {'7': 0});
      await expectLater(
        store.record({'11': 1}, 1, ''),
        throwsA(isA<PosError>()),
      );
      await store.close();

      store = OfflineStore(NativeDatabase(path));
      addTearDown(store.close);
      final queue = await store.pending();
      expect(queue.length, 10);
      expect(queue.first, card);
      await expectLater(store.seal(), throwsA(isA<PosError>()));
      for (final row in queue) {
        await store.acknowledge(row['sequence'] as int, 'S-${row['sequence']}');
      }
      expect(await store.seal(), 10);
      expect(await store.history(), hasLength(10));
      await expectLater(
        store.record({'11': 1}, 1, ''),
        throwsA(isA<PosError>()),
      );
      await store.resetAfterRelease(card['lease_id'] as String);
      expect(await store.state(), isNull);
    },
  );

  test(
    'an expired offline shift cannot start a cash sale or a terminal charge',
    () async {
      final store = OfflineStore(NativeDatabase.memory());
      addTearDown(store.close);
      await activate(store, expired: true);
      await expectLater(
        store.record({'11': 1}, 1, ''),
        throwsA(isA<PosError>()),
      );
      await expectLater(store.holdCard({'11': 1}, 2), throwsA(isA<PosError>()));
      expect(await store.pending(), isEmpty);
      expect(await store.available(), {'7': 10000});
    },
  );
}
