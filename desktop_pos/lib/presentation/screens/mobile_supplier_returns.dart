import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<void> showMobileSupplierReturn(
  BuildContext context,
  Cashier session, {
  Json? document,
}) async {
  if (!session.can('supplier.return')) return;
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => document == null
          ? _ReturnEditor(session: session)
          : MobileSupplierReturn(session: session, id: document['id'] as int),
    ),
  );
}

class MobileSupplierReturn extends StatefulWidget {
  const MobileSupplierReturn({
    super.key,
    required this.session,
    required this.id,
  });
  final Cashier session;
  final int id;
  @override
  State<MobileSupplierReturn> createState() => _MobileSupplierReturnState();
}

class _MobileSupplierReturnState extends State<MobileSupplierReturn> {
  late Future<Json> result = load();
  bool busy = false;
  String? error;
  String get path => 'supplier-returns/${widget.id}/';
  Future<Json> load() async {
    if (!widget.session.can('supplier.return')) {
      throw const PosError('Qaytarish uchun ruxsat yo‘q.');
    }
    return map(await widget.session.api.get(path));
  }

  void reload() => setState(() {
    result = load();
  });
  Future<void> act(String action) async {
    if (busy) return;
    final accepted = await confirm(
      context,
      action == 'complete'
          ? 'Qaytarishni yakunlaysizmi?'
          : 'Qoralamani bekor qilasizmi?',
      action == 'complete' ? 'Yakunlash' : 'Bekor qilish',
    );
    if (!accepted || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.post('$path$action/', {});
    } catch (e) {
      if (mounted) error = '$e';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          result = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Ta’minotchiga qaytarish'),
        automaticallyImplyLeading: !busy,
        actions: [
          IconButton(
            onPressed: busy ? null : reload,
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Json>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${snapshot.error}'),
                    OutlinedButton(
                      onPressed: reload,
                      child: const Text('Qayta urinish'),
                    ),
                  ],
                ),
              );
            }
            final doc = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${doc['number']}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                info('Ta’minotchi', doc['supplier_name']),
                info('Holati', statusName(doc['status'])),
                info(
                  'Jami',
                  '${money(doc['total_amount'])} so‘m',
                  strong: true,
                ),
                if (doc['purchase'] != null)
                  info('Kirim', '#${doc['purchase']}'),
                info('Sabab', doc['reason']),
                if (error != null) alert(error!, danger: true),
                for (final row in rows(doc['items']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${row['product_name']}'),
                    subtitle: Text(
                      'Partiya #${row['batch']} · ${quantity(number(row['base_quantity']))} asosiy birlik${row['batch_expiry'] == null ? '' : '\nMuddati: ${row['batch_expiry']}'}',
                    ),
                    trailing: widget.session.can('stock.view_cost')
                        ? Text('${money(row['total'])} so‘m')
                        : null,
                  ),
                if (doc['status'] == 'draft') ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            await Navigator.push<Json>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => _ReturnEditor(
                                  session: widget.session,
                                  document: doc,
                                ),
                              ),
                            );
                            if (mounted) reload();
                          },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Qoralamani tahrirlash'),
                  ),
                  FilledButton(
                    onPressed: busy ? null : () => act('complete'),
                    child: const Text('Qaytarishni yakunlash'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => act('cancel'),
                    child: const Text('Qoralamani bekor qilish'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _ReturnEditor extends StatefulWidget {
  const _ReturnEditor({required this.session, this.document});
  final Cashier session;
  final Json? document;
  @override
  State<_ReturnEditor> createState() => _ReturnEditorState();
}

class _ReturnEditorState extends State<_ReturnEditor> {
  late Json? supplier = widget.document == null
      ? null
      : {
          'id': widget.document!['supplier'],
          'name': widget.document!['supplier_name'],
        };
  late Json? purchase = widget.document?['purchase'] == null
      ? null
      : {
          'id': widget.document!['purchase'],
          'number': '#${widget.document!['purchase']}',
        };
  late final reason = TextEditingController(
    text: '${widget.document?['reason'] ?? ''}',
  );
  late final List<Json> items = rows(
    widget.document?['items'],
  ).map((row) => {...row}).toList();
  bool busy = false;
  bool uncertain = false;
  String? error;
  bool get canPick =>
      widget.session.can('product.view') && widget.session.can('report.stock');
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<Json?> pick(
    String title,
    String endpoint,
    String Function(Json) label, {
    Json filters = const {},
  }) => Navigator.push<Json>(
    context,
    MaterialPageRoute(
      builder: (route) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SearchResults(
              hint: 'Qidirish',
              search: (query) async => rows(
                await widget.session.api.get(endpoint, {
                  ...filters,
                  'search': query,
                  'page_size': 50,
                }),
              ),
              label: label,
              onPick: (row) => Navigator.pop(route, row),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> chooseSupplier() async {
    final selected = await pick(
      'Ta’minotchini tanlang',
      'suppliers/',
      (row) => '${row['name']}',
    );
    if (!mounted || selected == null) return;
    setState(() {
      supplier = selected;
      purchase = null;
    });
  }

  Future<void> choosePurchase() async {
    final selected = await pick(
      'Kirimni tanlang',
      'purchases/',
      (row) => '${row['number']}',
      filters: {'supplier': supplier!['id'], 'status': 'received'},
    );
    if (mounted && selected != null) setState(() => purchase = selected);
  }

  Future<void> editLine([int? index]) async {
    final current = index == null ? null : items[index];
    final product = current == null
        ? await pick(
            'Tovarni tanlang',
            'products/',
            (row) => '${row['name']}',
            filters: {'in_stock': true},
          )
        : {'id': current['product'], 'name': current['product_name']};
    if (!mounted || product == null) return;
    final batch = current == null
        ? await pick(
            'Partiyani tanlang',
            'batches/',
            (row) =>
                '${row['batch_number']} · ${quantity(number(row['remaining_quantity']))} qoldi',
            filters: {'product': product['id'], 'available': true},
          )
        : {'id': current['batch']};
    if (!mounted || batch == null) return;
    var amount = current == null ? '1' : '${current['base_quantity']}';
    final saved = await formDialog<Json>(
      context,
      title: '${product['name']}',
      content: (_, saving, _) => input(
        label: 'Miqdor (asosiy birlikda)',
        initial: amount,
        enabled: !saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        change: (value) => amount = value,
      ),
      save: () async {
        final value = num.tryParse(
          amount.replaceAll(' ', '').replaceAll(',', '.'),
        );
        if (value == null ||
            !value.isFinite ||
            value <= 0 ||
            value > 999999999.999 ||
            (value * 1000 - (value * 1000).round()).abs() > 0.000001) {
          throw const PosError('Musbat miqdor kiriting, aniqlik 0,001 gacha.');
        }
        return {
          'product': product['id'],
          'product_name': product['name'],
          'batch': batch['id'],
          'base_quantity': quantity(value),
        };
      },
    );
    if (!mounted || saved == null) return;
    setState(() {
      if (index == null) {
        items.add(saved);
      } else {
        items[index] = saved;
      }
    });
  }

  Future<void> save() async {
    if (busy || uncertain) return;
    if (supplier == null || items.isEmpty) {
      setState(() => error = 'Ta’minotchi va kamida bitta qatorni kiriting.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = <String, dynamic>{
        'supplier': supplier!['id'],
        'purchase': purchase?['id'],
        'reason': reason.text.trim(),
        'items': [
          for (final row in items)
            {
              'product': row['product'],
              'batch': row['batch'],
              'base_quantity': row['base_quantity'],
            },
        ],
      };
      final id = widget.document?['id'];
      final response = id == null
          ? await widget.session.api.post('supplier-returns/', body)
          : map(
              await widget.session.api.request(
                'PATCH',
                'supplier-returns/$id/',
                body: body,
              ),
            );
      if (!mounted) return;
      setState(() => busy = false);
      if (id == null) {
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute(
            builder: (_) => MobileSupplierReturn(
              session: widget.session,
              id: response['id'] as int,
            ),
          ),
        );
      } else {
        Navigator.pop(context, response);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        uncertain = e is! PosError || e.status == null || e.status! >= 500;
        error = uncertain
            ? 'Javob kelmadi. Qayta saqlashdan oldin qaytarishlar ro‘yxatini tekshiring.'
            : '$e';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.document == null ? 'Yangi qaytarish' : 'Qoralamani tahrirlash',
        ),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null) alert(error!, danger: true),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ta’minotchi'),
              subtitle: Text('${supplier?['name'] ?? 'Tanlanmagan'}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy || uncertain || !widget.session.can('purchase.create')
                  ? null
                  : chooseSupplier,
            ),
            if (!widget.session.can('purchase.create'))
              const Text(
                'Ta’minotchini tanlash uchun kirimlarni ko‘rish huquqi kerak.',
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kirim (ixtiyoriy)'),
              subtitle: Text(
                '${purchase?['number'] ?? 'Kirimga bog‘lanmagan'}',
              ),
              onTap:
                  busy ||
                      uncertain ||
                      supplier == null ||
                      !widget.session.can('purchase.create')
                  ? null
                  : choosePurchase,
              trailing: purchase == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      tooltip: 'Kirimni olib tashlash',
                      onPressed: busy || uncertain
                          ? null
                          : () => setState(() => purchase = null),
                      icon: const Icon(Icons.close),
                    ),
            ),
            input(
              controller: reason,
              label: 'Sabab',
              enabled: !busy && !uncertain,
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < items.length; index++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${items[index]['product_name']}'),
                subtitle: Text(
                  'Partiya #${items[index]['batch']} · ${items[index]['base_quantity']} asosiy birlik',
                ),
                onTap: busy || uncertain ? null : () => editLine(index),
                trailing: IconButton(
                  tooltip: 'Qatorni o‘chirish',
                  onPressed: busy || uncertain
                      ? null
                      : () => setState(() => items.removeAt(index)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            OutlinedButton.icon(
              onPressed: busy || uncertain || !canPick
                  ? null
                  : () => editLine(),
              icon: const Icon(Icons.add),
              label: const Text('Tovar qo‘shish'),
            ),
            if (!canPick)
              const Text(
                'Tovar va partiya tanlash uchun katalog va ombor huquqlari kerak.',
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: busy || uncertain ? null : save,
          child: Text(busy ? 'Saqlanmoqda…' : 'Qoralamani saqlash'),
        ),
      ),
    ),
  );
}
