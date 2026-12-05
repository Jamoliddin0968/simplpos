import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';

import 'offline_store.dart';

class OfflineSync {
  const OfflineSync(this.store);
  final OfflineStore store;

  Future<void> activate(PosApi api, int cashier, int shift) async {
    final lease = await store.prepare(api.base.toString(), cashier, shift);
    if (lease['snapshot'] != null) return;
    final Json snapshot;
    try {
      snapshot = await api.post('offline/start/', {
        'lease_id': lease['id'],
        'device': lease['device'],
        'shift_id': shift,
      });
    } on PosError catch (error) {
      if (error.status == 400) {
        await store.discardPreparation(lease['id'] as String);
      }
      rethrow;
    }
    await store.activate(lease, snapshot);
  }

  Future<void> upload(PosApi api) async {
    final lease = await store.state();
    if (lease == null || lease['server'] != api.base.toString()) {
      throw const PosError('Oflayn smena serveri mos kelmadi.');
    }
    for (final operation in await store.pending()) {
      final receipt = await api.post('offline/sale/', operation);
      final number = receipt['number'];
      if (number is! String || number.isEmpty) {
        throw const PosError('Server chek raqamini qaytarmadi.');
      }
      await store.acknowledge(operation['sequence'] as int, number);
    }
  }

  Future<void> release(PosApi api) async {
    await upload(api);
    final lease = (await store.state())!;
    final result = await api.post('offline/release/', {
      'lease_id': lease['id'],
      'device': lease['device'],
      'last_sequence': await store.seal(),
    });
    if (result['released'] != true) {
      throw const PosError('Server oflayn smena yakunini tasdiqlamadi.');
    }
    await store.resetAfterRelease(lease['id'] as String);
  }
}
