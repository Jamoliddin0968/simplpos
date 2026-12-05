import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

class StoreOperations {
  const StoreOperations(this.session);
  final Cashier session;

  Future<Json?> _pick(
    BuildContext context,
    String title,
    String endpoint,
    String field, {
    Json filters = const {},
  }) => showDialog<Json>(
    context: context,
    builder: (dialog) => WorkDialog(
      title: Text(title),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Bekor'),
        ),
      ],
      content: SizedBox(
        width: 400,
        height: 320,
        child: SearchResults(
          search: (value) async => rows(
            await session.api.get(endpoint, {
              ...filters,
              'search': value,
              'page_size': 50,
            }),
          ),
          label: (row) => '${row[field] ?? '#${row['id']}'}',
          hint: 'Qidirish',
          onPick: (row) => Navigator.pop(dialog, row),
        ),
      ),
    ),
  );

  Widget _choice<T>(
    String label,
    T? value,
    Map<T, String> options,
    ValueChanged<T?>? change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: DropdownButtonFormField<T>(
      initialValue: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: change,
    ),
  );

  Widget _field(
    String label,
    String? initial,
    bool disabled,
    ValueChanged<String> change, {
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextFormField(
      initialValue: initial,
      enabled: !disabled,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(labelText: label),
      onChanged: change,
    ),
  );

  String _decimal(String value, int places, {bool positive = false}) {
    final normalized = value.trim().replaceAll(',', '.');
    final pattern = RegExp(
      r'^\d+(\.\d{1,'
      '$places'
      r'})?$',
    );
    if (!pattern.hasMatch(normalized) ||
        (positive && number(normalized) <= 0)) {
      throw const PosError('Sonni to‘g‘ri kiriting.');
    }
    return normalized;
  }

  Future<void> product(BuildContext context, Json? row) async {
    final data = row == null
        ? <String, dynamic>{}
        : map(await session.api.get('products/${row['id']}/'));
    final units = await session.api.list('units/');
    final canPrice = row == null || session.can('price.change');
    final priceTypes = canPrice
        ? await session.api.list('price-types/')
        : <Json>[];
    final defaultType = priceTypes
        .where((type) => type['is_default'] == true)
        .firstOrNull?['id'];
    final packages = rows(data['packages']);
    final base = packages
        .where((package) => package['is_base'] == true)
        .firstOrNull;
    final prices = rows(base?['prices']);
    final retail = prices
        .where((price) => price['price_type'] == defaultType)
        .reduceOrNull(
          (first, second) =>
              number(first['min_quantity']) <= number(second['min_quantity'])
              ? first
              : second,
        );
    var unit = (data['unit'] ?? units.firstOrNull?['id']) as int?;
    var name = '${data['name'] ?? ''}';
    final codes = List<String>.from(base?['barcodes'] as List? ?? []);
    var barcode = codes.firstOrNull ?? '';
    var price = '${retail?['price'] ?? ''}';
    final initialPrice = price;
    if (!context.mounted) return;
    await formDialog<bool>(
      context,
      title: row == null ? 'Yangi tovar' : 'Tovarni tahrirlash',
      content: (update, disabled, _) => Column(
        children: [
          _field('Nomi', name, disabled, (value) => name = value),
          _choice<int>(
            'Birlik',
            unit,
            {for (final row in units) row['id'] as int: '${row['name']}'},
            disabled
                ? null
                : (value) {
                    unit = value;
                    update();
                  },
          ),
          _field(
            'Asosiy shtrix-kod',
            barcode,
            disabled,
            (value) => barcode = value,
          ),
          if (defaultType != null)
            _field(
              'Chakana narx',
              price,
              disabled,
              (value) => price = value,
              numeric: true,
            ),
        ],
      ),
      save: () async {
        if (name.trim().isEmpty || unit == null) {
          throw const PosError('Nom va birlikni kiriting.');
        }
        final body = <String, dynamic>{'name': name.trim(), 'unit': unit};
        if (row == null ||
            barcode.trim() != (codes.firstOrNull ?? '') ||
            price != initialPrice) {
          final rest = codes.skip(1).where((code) => code != barcode.trim());
          final basePackage = <String, dynamic>{
            ...?base,
            'name': base?['name'] ?? 'Asosiy',
            'ratio': '1.000',
            'is_base': true,
            'barcodes': [
              if (barcode.trim().isNotEmpty) barcode.trim(),
              ...rest,
            ],
          };
          if (price != initialPrice) {
            final changed = _decimal(price, 2);
            basePackage['prices'] = [
              for (final entry in prices)
                if (!identical(entry, retail)) entry,
              {
                'price_type': defaultType,
                'min_quantity': retail?['min_quantity'] ?? '1.000',
                'price': changed,
              },
            ];
          }
          body['packages'] = [
            basePackage,
            ...packages.where((package) => package['is_base'] != true),
          ];
        }
        if (row == null) {
          await session.api.post('products/', body);
        } else {
          await session.api.request(
            'PATCH',
            'products/${row['id']}/',
            body: body,
          );
        }
        return true;
      },
    );
  }

  Future<void> purchase(BuildContext context, Json? row) async {
    if (row != null) {
      await _document(
        context,
        row,
        'purchases/',
        'Kirim',
        action: 'receive',
        actionText: 'Qabul qilish',
        canApply: session.can('purchase.receive'),
      );
      return;
    }
    final supplier = await _pick(
      context,
      'Ta’minotchini tanlang',
      'suppliers/',
      'name',
    );
    if (supplier == null || !context.mounted) return;
    await _stockDocumentForm(
      context,
      title: 'Yangi kirim',
      endpoint: 'purchases/',
      fields: () => {'supplier': supplier['id']},
      add: _purchaseLine,
    );
  }

  Future<Json?> _purchaseLine(BuildContext context) async {
    final product = await _pick(
      context,
      'Tovarni tanlang',
      'products/',
      'name',
      filters: {'is_active': true},
    );
    if (product == null || !context.mounted) return null;
    final data = map(await session.api.get('products/${product['id']}/'));
    final packages = rows(
      data['packages'],
    ).where((row) => row['is_active'] == true);
    var package =
        (packages.where((row) => row['is_base'] == true).firstOrNull ??
                packages.firstOrNull)?['id']
            as int?;
    var count = '';
    var cost = '';
    var batchNumber = '';
    DateTime? expiry;
    if (!context.mounted) return null;
    return formDialog<Json>(
      context,
      title: '${product['name']}',
      content: (update, disabled, _) => Builder(
        builder: (dialog) => Column(
          children: [
            _choice<int>(
              'Qadoq',
              package,
              {for (final row in packages) row['id'] as int: '${row['name']}'},
              disabled
                  ? null
                  : (value) {
                      package = value;
                      update();
                    },
            ),
            _field('Miqdor', count, disabled, (v) => count = v, numeric: true),
            _field(
              'Birlik tannarxi',
              cost,
              disabled,
              (v) => cost = v,
              numeric: true,
            ),
            _field(
              'Partiya raqami',
              batchNumber,
              disabled,
              (v) => batchNumber = v,
            ),
            TextButton(
              onPressed: disabled
                  ? null
                  : () async {
                      final value = await showDatePicker(
                        context: dialog,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        initialDate: expiry ?? DateTime.now(),
                      );
                      if (dialog.mounted && value != null) {
                        expiry = value;
                        update();
                      }
                    },
              child: Text(
                expiry == null ? 'Yaroqlilik muddati' : isoDate(expiry!),
              ),
            ),
          ],
        ),
      ),
      submitLabel: 'Qo‘shish',
      save: () async {
        if (package == null) throw const PosError('Qadoqni tanlang.');
        if (data['track_expiry'] == true && expiry == null) {
          throw const PosError('Yaroqlilik muddatini kiriting.');
        }
        return {
          'display': data['name'],
          'product': data['id'],
          'package': package,
          'quantity': _decimal(count, 3, positive: true),
          'cost_price': _decimal(cost, 2),
          'batch_number': batchNumber.trim(),
          if (expiry != null) 'expiry_date': isoDate(expiry!),
        };
      },
    );
  }

  Future<void> writeOff(BuildContext context, Json? row) async {
    if (row != null) {
      await _document(
        context,
        row,
        'write-offs/',
        'Hisobdan chiqarish',
        action: 'approve',
        actionText: 'Tasdiqlash',
        canApply: session.can('write_off.approve'),
      );
      return;
    }
    const reasons = {
      'expired': 'Muddati o‘tgan',
      'damaged': 'Buzilgan',
      'lost': 'Yo‘qolgan',
      'internal_use': 'Ichki ehtiyoj',
      'other': 'Boshqa',
    };
    var reason = 'damaged';
    await _stockDocumentForm(
      context,
      title: 'Hisobdan chiqarish',
      endpoint: 'write-offs/',
      fields: () => {'reason': reason},
      header: (update, disabled, _) => _choice<String>(
        'Sabab',
        reason,
        reasons,
        disabled
            ? null
            : (value) {
                if (value != null) reason = value;
                update();
              },
      ),
      add: _writeOffLine,
    );
  }

  Future<Json?> _writeOffLine(BuildContext context) async {
    final batch = await _pick(
      context,
      'Partiyani tanlang',
      'batches/',
      'product_name',
      filters: {'available': true},
    );
    if (batch == null || !context.mounted) return null;
    var count = '';
    return formDialog<Json>(
      context,
      title: '${batch['product_name']} · ${batch['batch_number']}',
      content: (_, disabled, _) => Column(
        children: [
          Text('Qoldiq: ${batch['remaining_quantity']}'),
          _field('Miqdor', count, disabled, (v) => count = v, numeric: true),
        ],
      ),
      submitLabel: 'Qo‘shish',
      save: () async {
        final amount = _decimal(count, 3, positive: true);
        if (number(amount) > number(batch['remaining_quantity'])) {
          throw const PosError('Miqdor qoldiqdan ko‘p.');
        }
        return {
          'display': '${batch['product_name']} · ${batch['batch_number']}',
          'product': batch['product'],
          'batch': batch['id'],
          'quantity': amount,
        };
      },
    );
  }

  Future<void> _stockDocumentForm(
    BuildContext context, {
    required String title,
    required String endpoint,
    required Json Function() fields,
    required Future<Json?> Function(BuildContext) add,
    FormContent? header,
  }) async {
    final lines = <Json>[];
    await formDialog<bool>(
      context,
      title: title,
      content: (update, disabled, submit) => Builder(
        builder: (dialog) => Column(
          children: [
            if (header != null) header(update, disabled, submit),
            for (final line in lines)
              ListTile(
                title: Text('${line['display']}'),
                subtitle: Text('${line['quantity']}'),
                trailing: IconButton(
                  onPressed: disabled
                      ? null
                      : () {
                          lines.remove(line);
                          update();
                        },
                  tooltip: 'O‘chirish',
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            TextButton.icon(
              onPressed: disabled
                  ? null
                  : () async {
                      final line = await add(dialog);
                      if (dialog.mounted && line != null) {
                        lines.add(line);
                        update();
                      }
                    },
              icon: const Icon(Icons.add),
              label: const Text('Tovar qo‘shish'),
            ),
          ],
        ),
      ),
      submitLabel: 'Qoralama saqlash',
      save: () async {
        if (lines.isEmpty) throw const PosError('Kamida bitta tovar qo‘shing.');
        await session.api.post(endpoint, {
          ...fields(),
          'items': [
            for (final line in lines) {...line}..remove('display'),
          ],
        });
        return true;
      },
    );
  }

  Future<void> _document(
    BuildContext context,
    Json row,
    String endpoint,
    String title, {
    required String action,
    required String actionText,
    required bool canApply,
  }) async {
    final path = '$endpoint${row['id']}/';
    final data = map(await session.api.get(path));
    if (!context.mounted) return;
    final canSubmit = canApply && data['status'] == 'draft';
    final description = [
      for (final item in rows(data['items']))
        Text('${item['product_name']} · ${item['quantity']}'),
      Text('Jami: ${money(data['total_amount'])} so‘m'),
    ];
    if (canSubmit) {
      await formDialog<bool>(
        context,
        title: '$title ${data['number']}',
        content: (_, _, _) => Column(children: description),
        submitLabel: actionText,
        save: () async {
          await session.api.post('$path$action/', {});
          return true;
        },
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('$title ${data['number']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: description,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Yopish'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> inventory(BuildContext context, Json? row) async {
    if (row == null) {
      var note = '';
      await formDialog<bool>(
        context,
        title: 'Yangi inventarizatsiya',
        content: (_, disabled, _) =>
            _field('Izoh', note, disabled, (value) => note = value),
        save: () async {
          await session.api.post('inventories/', {
            'responsible_user': session.user!['id'],
            'note': note.trim(),
          });
          return true;
        },
      );
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _InventoryCount(session, row)),
    );
  }
}

class _InventoryCount extends StatefulWidget {
  const _InventoryCount(this.session, this.record);
  final Cashier session;
  final Json record;

  @override
  State<_InventoryCount> createState() => _InventoryCountState();
}

class _InventoryCountState extends State<_InventoryCount> {
  late Json record = widget.record;
  late final path = 'inventories/${widget.record['id']}/';
  int page = 1;
  String search = '';
  bool busy = false;
  late Future<Object?> items = load();

  Future<Object?> load() => widget.session.api.get('${path}items/', {
    'page': page,
    'page_size': 30,
    'search': search,
  });

  Future<void> change(String action) async {
    if (busy ||
        !await confirm(
          context,
          action == 'start'
              ? 'Sanashni boshlaysizmi?'
              : 'Inventarizatsiyani yakunlaysizmi?',
          'Tasdiqlash',
        ) ||
        !mounted ||
        busy) {
      return;
    }
    setState(() => busy = true);
    try {
      final value = await widget.session.api.post('$path$action/', {});
      if (mounted) {
        setState(() {
          record = value;
          page = 1;
          items = load();
        });
      }
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> count(Json row) async {
    var actual = '${row['actual_quantity'] ?? ''}';
    final saved = await formDialog<bool>(
      context,
      title: '${row['product_name']}',
      content: (_, disabled, _) => StoreOperations(widget.session)._field(
        'Sanalgan miqdor',
        actual,
        disabled,
        (value) => actual = value,
        numeric: true,
      ),
      save: () async {
        final value = StoreOperations(widget.session)._decimal(actual, 3);
        await widget.session.api.request(
          'POST',
          '${path}items/',
          body: [
            {'id': row['id'], 'actual_quantity': value},
          ],
        );
        return true;
      },
    );
    if (saved == true && mounted) setState(() => items = load());
  }

  @override
  Widget build(BuildContext context) {
    final status = record['status'];
    return Scaffold(
      appBar: AppBar(
        title: Text('${record['number']}'),
        actions: [
          if (status == 'draft' || status == 'counting')
            TextButton(
              onPressed: busy
                  ? null
                  : () => change(status == 'draft' ? 'start' : 'complete'),
              child: Text(status == 'draft' ? 'Boshlash' : 'Yakunlash'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(labelText: 'Tovar qidirish'),
                textInputAction: TextInputAction.search,
                onSubmitted: (value) => setState(() {
                  search = value.trim();
                  page = 1;
                  items = load();
                }),
              ),
            ),
            Expanded(
              child: FutureBuilder(
                future: items,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(() => items = load()),
                        child: Text('${snapshot.error} · Qayta urinish'),
                      ),
                    );
                  }
                  final entries = rows(snapshot.data);
                  final next = map(snapshot.data)['next'] != null;
                  return ListView(
                    children: [
                      if (entries.isEmpty)
                        const ListTile(title: Text('Ro‘yxat bo‘sh')),
                      for (final row in entries)
                        ListTile(
                          title: Text('${row['product_name']}'),
                          subtitle: Text(
                            'Qoldiq: ${row['expected_quantity']} · Sanaldi: ${row['actual_quantity'] ?? '—'}${row['batch_expiry'] == null ? '' : ' · ${row['batch_expiry']}'}',
                          ),
                          onTap: busy || status != 'counting'
                              ? null
                              : () => count(row),
                        ),
                      if (page > 1 || next)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Oldingi sahifa',
                              icon: const Icon(Icons.chevron_left),
                              onPressed: page == 1
                                  ? null
                                  : () => setState(() {
                                      page--;
                                      items = load();
                                    }),
                            ),
                            Text('$page'),
                            IconButton(
                              tooltip: 'Keyingi sahifa',
                              icon: const Icon(Icons.chevron_right),
                              onPressed: !next
                                  ? null
                                  : () => setState(() {
                                      page++;
                                      items = load();
                                    }),
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension _ReduceOrNull<T> on Iterable<T> {
  T? reduceOrNull(T Function(T, T) combine) => isEmpty ? null : reduce(combine);
}
