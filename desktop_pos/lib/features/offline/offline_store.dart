import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:simplpos_cashier/core/values.dart';

/// Device-local reservation, stock ledger and transactional outbox.
class OfflineStore extends GeneratedDatabase {
  OfflineStore(super.executor);

  static final OfflineStore device = OfflineStore(
    LazyDatabase(() async {
      final directory = await getApplicationSupportDirectory();
      return NativeDatabase.createInBackground(
        File('${directory.path}/offline-sales.sqlite3'),
      );
    }),
  );

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement('''
        CREATE TABLE lease (
          slot INTEGER PRIMARY KEY CHECK (slot = 1),
          id TEXT NOT NULL, device TEXT NOT NULL, server TEXT NOT NULL,
          cashier INTEGER NOT NULL, shift_id INTEGER NOT NULL,
          snapshot TEXT, draft TEXT, next_sequence INTEGER NOT NULL DEFAULT 1,
          sealed INTEGER NOT NULL DEFAULT 0,
          base_wall INTEGER, base_server INTEGER, last_wall INTEGER
        )
      ''');
      await customStatement('''
        CREATE TABLE stock (
          product TEXT PRIMARY KEY, remaining INTEGER NOT NULL CHECK (remaining >= 0)
        )
      ''');
      await customStatement('''
        CREATE TABLE outbox (
          seq INTEGER PRIMARY KEY, payload TEXT NOT NULL, receipt TEXT
        )
      ''');
    },
  );

  Future<Json?> state() async =>
      (await customSelect('SELECT * FROM lease').getSingleOrNull())?.data;

  Future<Json> prepare(
    String server,
    int cashier,
    int shift,
  ) => transaction(() async {
    final current = await state();
    if (current != null) {
      if (current['server'] != server ||
          current['cashier'] != cashier ||
          current['shift_id'] != shift) {
        throw const PosError('Qurilmada yakunlanmagan oflayn smena bor.');
      }
      return current;
    }
    await customStatement(
      'INSERT INTO lease (slot, id, device, server, cashier, shift_id) VALUES (1, ?, ?, ?, ?, ?)',
      [checkoutKey(), checkoutKey(), server, cashier, shift],
    );
    return (await state())!;
  });

  Future<void> discardPreparation(String id) => customStatement(
    'DELETE FROM lease WHERE slot = 1 AND id = ? AND snapshot IS NULL',
    [id],
  );

  Future<void> activate(Json lease, Json snapshot) => transaction(() async {
    final current = await state();
    if (current?['id'] != lease['id'] ||
        snapshot['id'] != lease['id'] ||
        snapshot['shift_id'] != lease['shift_id']) {
      throw const PosError('Oflayn smena javobi mos kelmadi.');
    }
    if (current!['snapshot'] != null) return;
    if (snapshot['accepted'] != 0) {
      throw const PosError(
        'Oflayn qurilma jurnali topilmadi. Menejer bilan tekshiring.',
      );
    }
    final wall = DateTime.now().millisecondsSinceEpoch;
    final server = DateTime.parse(
      snapshot['server_time'] as String,
    ).millisecondsSinceEpoch;
    await customStatement(
      'UPDATE lease SET snapshot = ?, base_wall = ?, base_server = ?, last_wall = ? WHERE slot = 1',
      [jsonEncode(snapshot), wall, server, wall],
    );
    for (final entry in map(snapshot['stock']).entries) {
      await customStatement('INSERT INTO stock VALUES (?, ?)', [
        entry.key,
        (number(entry.value) * 1000).round(),
      ]);
    }
  });

  Future<Json> available() async => {
    for (final row in await customSelect(
      'SELECT product, remaining FROM stock',
    ).get())
      row.read<String>('product'): row.read<int>('remaining'),
  };

  DateTime saleTime(Json lease, Json snapshot, DateTime wall) {
    if (lease['sealed'] == 1 ||
        wall.millisecondsSinceEpoch < (lease['last_wall'] as int)) {
      throw const PosError(
        'Oflayn smena yakunlanmoqda yoki qurilma vaqti o‘zgargan.',
      );
    }
    final time = DateTime.fromMillisecondsSinceEpoch(
      (lease['base_server'] as int) +
          wall.millisecondsSinceEpoch -
          (lease['base_wall'] as int),
      isUtc: true,
    );
    if (!time.isBefore(DateTime.parse(snapshot['expires_at'] as String))) {
      throw const PosError(
        'Oflayn smena muddati tugagan. Saqlangan sotuvlarni yuboring.',
      );
    }
    return time;
  }

  ({List<Json> lines, Map<String, int> usage, int total}) _saleItems(
    Json snapshot,
    Json items,
  ) {
    if (items.isEmpty || items.length > 100) {
      throw const PosError('Tovarlarni tekshiring.');
    }
    final catalog = {
      for (final row in rows(snapshot['catalog'])) '${row['package_id']}': row,
    };
    final lines = <Json>[];
    final usage = <String, int>{};
    var total = 0;
    for (final entry in items.entries) {
      final row = catalog[entry.key];
      final count = entry.value;
      if (row == null || count is! int || count <= 0 || count > 999999) {
        throw const PosError('Tovar yoki miqdor noto‘g‘ri.');
      }
      final product = '${row['product_id']}';
      final used = (number(row['ratio']) * 1000).round() * count;
      usage.update(product, (old) => old + used, ifAbsent: () => used);
      total += minor(row['price']) * count;
      lines.add({'package_id': row['package_id'], 'quantity': count});
    }
    if (total > 99999999999999) {
      throw const PosError('Sotuv summasi limitdan oshdi.');
    }
    return (lines: lines, usage: usage, total: total);
  }

  Future<void> holdCard(Json items, int method) => transaction(() async {
    final lease = (await state())!;
    final snapshot = map(jsonDecode(lease['snapshot'] as String));
    if (lease['draft'] != null) {
      throw const PosError('Avval oldingi terminal to‘lovini tekshiring.');
    }
    if (!rows(
      snapshot['methods'],
    ).any((row) => row['id'] == method && row['type'] == 'card')) {
      throw const PosError('Terminal to‘lov usulini tanlang.');
    }
    final sale = _saleItems(snapshot, items);
    final stock = await available();
    if (sale.usage.entries.any(
      (entry) => entry.value > (stock[entry.key] as int? ?? 0),
    )) {
      throw const PosError('Oflayn tovar qoldig‘i yetarli emas.');
    }
    final wall = DateTime.now();
    final started = saleTime(lease, snapshot, wall);
    await customStatement(
      'UPDATE lease SET draft = ?, last_wall = ? WHERE slot = 1',
      [
        jsonEncode({
          'items': items,
          'method': method,
          'started': started.toIso8601String(),
        }),
        wall.millisecondsSinceEpoch,
      ],
    );
  });

  Future<void> cancelCard() =>
      customStatement('UPDATE lease SET draft = NULL WHERE slot = 1');

  Future<Json> record(
    Json items,
    int methodId,
    String reference,
  ) => transaction(() async {
    final lease = (await state())!;
    final snapshot = map(jsonDecode(lease['snapshot'] as String));
    final wall = DateTime.now();
    DateTime timestamp;
    final method = rows(
      snapshot['methods'],
    ).where((row) => row['id'] == methodId).firstOrNull;
    if (method == null) {
      throw const PosError('Tovarlar va to‘lov usulini tekshiring.');
    }
    final ref = reference.trim();
    if (method['type'] == 'card') {
      final draft = map(jsonDecode(lease['draft'] as String? ?? '{}'));
      if (ref.isEmpty ||
          draft['method'] != methodId ||
          jsonEncode(draft['items']) != jsonEncode(items)) {
        throw const PosError(
          'Terminal holati va tranzaksiya raqamini tekshiring.',
        );
      }
      timestamp = DateTime.parse(draft['started'] as String);
    } else {
      if (lease['draft'] != null) {
        throw const PosError('Avval terminal to‘lovini tekshiring.');
      }
      timestamp = saleTime(lease, snapshot, wall);
    }
    final sale = _saleItems(snapshot, items);
    for (final entry in sale.usage.entries) {
      final changed = await customUpdate(
        'UPDATE stock SET remaining = remaining - ? WHERE product = ? AND remaining >= ?',
        variables: [
          Variable<int>(entry.value),
          Variable<String>(entry.key),
          Variable<int>(entry.value),
        ],
      );
      if (changed != 1) {
        throw const PosError('Oflayn tovar qoldig‘i yetarli emas.');
      }
    }
    final sequence = lease['next_sequence'] as int;
    final payload = {
      'lease_id': lease['id'],
      'device': lease['device'],
      'key': checkoutKey(),
      'sequence': sequence,
      'occurred_at': timestamp.toIso8601String(),
      'items': sale.lines,
      'payments': [
        {
          'payment_method_id': methodId,
          'amount': decimal(sale.total),
          if (ref.isNotEmpty) 'transaction_ref': ref,
        },
      ],
    };
    await customStatement('INSERT INTO outbox (seq, payload) VALUES (?, ?)', [
      sequence,
      jsonEncode(payload),
    ]);
    await customStatement(
      'UPDATE lease SET next_sequence = ?, last_wall = ?, draft = NULL WHERE slot = 1',
      [
        sequence + 1,
        wall.millisecondsSinceEpoch < (lease['last_wall'] as int)
            ? lease['last_wall']
            : wall.millisecondsSinceEpoch,
      ],
    );
    return payload;
  });

  Future<List<Json>> pending() async => [
    for (final row in await customSelect(
      'SELECT payload FROM outbox WHERE receipt IS NULL ORDER BY seq',
    ).get())
      map(jsonDecode(row.read<String>('payload'))),
  ];

  Future<List<Json>> history() async => [
    for (final row in await customSelect(
      'SELECT * FROM outbox ORDER BY seq DESC',
    ).get())
      {
        ...map(jsonDecode(row.read<String>('payload'))),
        'receipt': row.data['receipt'],
      },
  ];

  Future<void> acknowledge(int sequence, String receipt) => customStatement(
    'UPDATE outbox SET receipt = ? WHERE seq = ?',
    [receipt, sequence],
  );

  Future<int> seal() => transaction(() async {
    final lease = (await state())!;
    if (lease['draft'] != null || (await pending()).isNotEmpty) {
      throw const PosError(
        'Avval terminal to‘lovini va yuborilmagan sotuvlarni tekshiring.',
      );
    }
    await customStatement('UPDATE lease SET sealed = 1 WHERE slot = 1');
    return (lease['next_sequence'] as int) - 1;
  });

  Future<void> resetAfterRelease(String id) => transaction(() async {
    final lease = await state();
    if (lease?['id'] != id || lease?['sealed'] != 1) {
      throw const PosError('Oflayn smena yakuni tasdiqlanmadi.');
    }
    await customStatement('DELETE FROM outbox');
    await customStatement('DELETE FROM stock');
    await customStatement('DELETE FROM lease');
  });
}
