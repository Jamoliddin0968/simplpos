import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileStockView { balances, batches, movements }

Future<void> showMobileStock(
  BuildContext context,
  Cashier session, {
  MobileStockView view = MobileStockView.balances,
  int? productId,
  String? productName,
  bool lowStock = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileStock(
      session: session,
      view: view,
      productId: productId,
      productName: productName,
      lowStock: lowStock,
    ),
  ),
);

class MobileStock extends StatefulWidget {
  const MobileStock({
    super.key,
    required this.session,
    this.view = MobileStockView.balances,
    this.productId,
    this.productName,
    this.lowStock = false,
  });

  final Cashier session;
  final MobileStockView view;
  final int? productId;
  final String? productName;
  final bool lowStock;

  @override
  State<MobileStock> createState() => _MobileStockState();
}

class _MobileStockState extends State<MobileStock> {
  final search = TextEditingController();
  late Json filters = {
    if (widget.view == MobileStockView.balances)
      if (widget.lowStock) 'low': '1' else 'in_stock': '1',
    if (widget.view == MobileStockView.batches) 'available': 'true',
    if (widget.productId != null) 'product': widget.productId,
  };
  int page = 1;
  late Future<Object?> result = load();

  bool get balances => widget.view == MobileStockView.balances;
  bool get batches => widget.view == MobileStockView.batches;
  bool get allowed =>
      widget.session.can(balances ? 'product.view' : 'report.stock');
  String get title => switch (widget.view) {
    MobileStockView.balances => 'Ombordagi qoldiqlar',
    MobileStockView.batches => 'Partiyalar',
    MobileStockView.movements => 'Ombor harakatlari',
  };
  String get path => switch (widget.view) {
    MobileStockView.balances => 'reports/stock-balances/',
    MobileStockView.batches => 'batches/',
    MobileStockView.movements => 'stock-movements/',
  };

  Future<Object?> load() async {
    if (!allowed) return null;
    return widget.session.api.get(path, {
      ...filters,
      'search': search.text.trim(),
      'page': page,
      'page_size': 30,
    });
  }

  void reload({bool reset = false}) => setState(() {
    if (reset) page = 1;
    result = load();
  });

  Future<void> filter() async {
    final selected = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _StockFilters(
        session: widget.session,
        view: widget.view,
        filters: filters,
        fixedProduct: widget.productId != null,
      ),
    );
    if (!mounted || selected == null) return;
    filters = selected;
    reload(reset: true);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        IconButton(
          onPressed: allowed ? () => reload() : null,
          icon: const Icon(Icons.refresh),
          tooltip: 'Yangilash',
        ),
      ],
    ),
    body: !allowed
        ? const Center(child: Text('Bu bo‘lim uchun ruxsat yo‘q.'))
        : SafeArea(
            child: Column(
              children: [
                if (widget.productName != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(widget.productName!),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      TextField(
                        controller: search,
                        decoration: InputDecoration(
                          labelText: balances
                              ? 'Nom, SKU yoki shtrix-kod'
                              : 'Tovar yoki partiya',
                          suffixIcon: IconButton(
                            onPressed: () => reload(reset: true),
                            icon: const Icon(Icons.search),
                            tooltip: 'Qidirish',
                          ),
                        ),
                        onSubmitted: (_) => reload(reset: true),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: filter,
                          icon: const Icon(Icons.filter_list),
                          label: Text('Filtrlar · ${filters.length}'),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: FutureBuilder<Object?>(
                    future: result,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${snapshot.error}',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: () => reload(),
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final data = map(snapshot.data);
                      final items = rows(snapshot.data);
                      final summary = map(data['summary']);
                      return Column(
                        children: [
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              children: [
                                if (balances && summary.isNotEmpty) ...[
                                  info('Tovarlar', summary['products']),
                                  info(
                                    'Sotuv narxida',
                                    '${money(summary['retail_value'])} so‘m',
                                  ),
                                  if (widget.session.can('stock.view_cost') &&
                                      summary['cost_value'] != null)
                                    info(
                                      'Tannarxda',
                                      '${money(summary['cost_value'])} so‘m',
                                    ),
                                  for (final unit in rows(summary['by_unit']))
                                    Text(
                                      '${quantity(number(unit['quantity']))} ${unit['unit']} · ${unit['products']} tovar',
                                    ),
                                  const Divider(),
                                ],
                                if (items.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                      'Bu filtrlar bo‘yicha ma’lumot yo‘q.',
                                    ),
                                  ),
                                for (final row in items) _row(row),
                              ],
                            ),
                          ),
                          if (page > 1 || data['next'] != null)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: TextButton(
                                      onPressed: page > 1
                                          ? () {
                                              page--;
                                              reload();
                                            }
                                          : null,
                                      child: const Text('Oldingi'),
                                    ),
                                  ),
                                  Text('$page-sahifa'),
                                  Expanded(
                                    child: TextButton(
                                      onPressed: data['next'] != null
                                          ? () {
                                              page++;
                                              reload();
                                            }
                                          : null,
                                      child: const Text('Keyingi'),
                                    ),
                                  ),
                                ],
                              ),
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

  Widget _row(Json row) {
    final label = balances ? row['name'] : row['product_name'];
    final amount = balances
        ? row['stock_quantity']
        : batches
        ? row['remaining_quantity']
        : row['quantity'];
    return Card(
      child: ListTile(
        isThreeLine: true,
        title: Text('$label'),
        subtitle: Text(
          balances
              ? '${quantity(number(amount))} ${row['unit']} · ${row['is_low'] == true ? 'Kam qolgan' : 'Qoldiq'}\n${row['retail_price'] == null ? 'Narx belgilanmagan' : '${money(row['retail_price'])} so‘m'}'
              : batches
              ? '${row['batch_number']} · ${quantity(number(amount))}\nMuddat: ${row['expiry_date'] ?? 'Belgilanmagan'}'
              : '${row['type_display']} · ${quantity(number(amount))}\n${row['status_display']} · ${timeText(row['created_at'])}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => _StockDetail(
              session: widget.session,
              view: widget.view,
              row: row,
            ),
          ),
        ),
      ),
    );
  }
}

class _StockDetail extends StatelessWidget {
  const _StockDetail({
    required this.session,
    required this.view,
    required this.row,
  });
  final Cashier session;
  final MobileStockView view;
  final Json row;

  @override
  Widget build(BuildContext context) {
    final balances = view == MobileStockView.balances;
    final batches = view == MobileStockView.batches;
    final product = balances ? row['id'] : row['product'];
    final name = '${balances ? row['name'] : row['product_name']}';
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (balances) ...[
              info('SKU', row['sku']),
              info('Kategoriya', row['category_name']),
              info(
                'Qoldiq',
                '${quantity(number(row['stock_quantity']))} ${row['unit']}',
              ),
              info('Minimal qoldiq', row['min_stock']),
              info(
                'Sotuv narxi',
                row['retail_price'] == null
                    ? null
                    : '${money(row['retail_price'])} so‘m',
              ),
              info(
                'Sotuv narxida qiymat',
                '${money(row['retail_value'])} so‘m',
              ),
            ] else if (batches) ...[
              info('Partiya raqami', row['batch_number']),
              info('Manba', _sources['${row['source']}'] ?? row['source']),
              info('Qabul qilingan', timeText(row['received_at'])),
              info('Yaroqlilik muddati', row['expiry_date']),
              info('Qolgan kun', row['days_left']),
              info('Boshlang‘ich miqdor', row['initial_quantity']),
              info('Qoldiq', row['remaining_quantity']),
            ] else ...[
              info('Harakat turi', row['type_display']),
              info('Holat', row['status_display']),
              info('Miqdor', row['quantity']),
              info('Qoldiq keyin', row['balance_after']),
              info('Sana', timeText(row['created_at'])),
              info('Partiya', row['batch']),
              info('Hujjat', '${row['document_type']} #${row['document_id']}'),
              info('Foydalanuvchi', row['user_name']),
            ],
            if (session.can('stock.view_cost') &&
                row[balances ? 'cost_value' : 'cost_price'] != null)
              info(
                balances ? 'Tannarxda qiymat' : 'Tannarx',
                '${money(row[balances ? 'cost_value' : 'cost_price'])} so‘m',
              ),
            if (session.can('report.stock') && product is int) ...[
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => showMobileStock(
                  context,
                  session,
                  view: MobileStockView.batches,
                  productId: product,
                  productName: name,
                ),
                child: const Text('Tovar partiyalari'),
              ),
              OutlinedButton(
                onPressed: () => showMobileStock(
                  context,
                  session,
                  view: MobileStockView.movements,
                  productId: product,
                  productName: name,
                ),
                child: const Text('Tovar harakatlari'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _sources = {
  'purchase': 'Kirim',
  'inventory_surplus': 'Inventarizatsiya ortiqchasi',
  'opening_balance': 'Boshlang‘ich qoldiq',
  'no_receipt': 'Kirimsiz sotuv',
};
const _movementTypes = {
  'purchase': 'Kirim',
  'sale': 'Sotuv',
  'sale_cancel': 'Sotuv bekor qilindi',
  'sale_return': 'Mijoz qaytardi',
  'supplier_return': 'Ta’minotchiga qaytarildi',
  'inventory': 'Inventarizatsiya',
  'write_off': 'Hisobdan chiqarish',
  'opening_balance': 'Boshlang‘ich qoldiq',
  'negative_settle': 'Manfiy qoldiq yopildi',
};

class _StockFilters extends StatefulWidget {
  const _StockFilters({
    required this.session,
    required this.view,
    required this.filters,
    required this.fixedProduct,
  });
  final Cashier session;
  final MobileStockView view;
  final Json filters;
  final bool fixedProduct;
  @override
  State<_StockFilters> createState() => _StockFiltersState();
}

class _StockFiltersState extends State<_StockFilters> {
  late Json values = {...widget.filters};
  bool get balances => widget.view == MobileStockView.balances;
  bool get batches => widget.view == MobileStockView.batches;
  String? categoryName;
  String? productName;
  String? error;
  bool picking = false;

  Future<void> pick({required bool product}) async {
    setState(() {
      picking = true;
      error = null;
    });
    try {
      final chosen = await showDialog<Json>(
        context: context,
        builder: (_) =>
            _StockReferencePicker(session: widget.session, product: product),
      );
      if (!mounted || chosen == null) return;
      setState(() {
        final key = product ? 'product' : 'category';
        values.remove(key);
        if (chosen['id'] != null) values[key] = chosen['id'];
        if (product) {
          productName = chosen['name'] as String?;
        } else {
          categoryName = chosen['name'] as String?;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          picking = false;
        });
      }
    }
  }

  Widget choice(String key, String label, Map<String, String> options) =>
      DropdownButtonFormField<String>(
        initialValue: values[key]?.toString() ?? '',
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem(value: '', child: Text('Hammasi')),
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: picking
            ? null
            : (value) => setState(() {
                values.remove(key);
                if (value != null && value.isNotEmpty) values[key] = value;
              }),
      );

  Future<void> date(String key) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse('${values[key]}') ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (mounted && selected != null) {
      setState(() {
        values[key] = isoDate(selected);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      16,
      16,
      16,
      MediaQuery.viewInsetsOf(context).bottom + 16,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Filtrlar', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (error != null) alert(error!, danger: true),
          if (picking) const LinearProgressIndicator(),
          if (balances) ...[
            choice('in_stock', 'Qoldiq', const {'1': 'Qoldig‘i bor'}),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kam qolganlar'),
              value: values['low'] == '1',
              onChanged: (value) => setState(() {
                values.remove('low');
                if (value) values['low'] = '1';
              }),
            ),
            OutlinedButton(
              onPressed: picking ? null : () => pick(product: false),
              child: Text(
                categoryName ??
                    (values['category'] == null
                        ? 'Kategoriya tanlash'
                        : 'Kategoriya #${values['category']}'),
              ),
            ),
          ] else ...[
            if (!widget.fixedProduct)
              OutlinedButton(
                onPressed: picking ? null : () => pick(product: true),
                child: Text(
                  productName ??
                      (values['product'] == null
                          ? 'Tovar tanlash'
                          : 'Tovar #${values['product']}'),
                ),
              ),
            if (batches) ...[
              choice('available', 'Qoldiq', const {
                'true': 'Qoldig‘i bor',
                'false': 'Tugagan',
              }),
              choice('expiring', 'Muddat', const {
                'true': 'Muddati yaqin yoki o‘tgan',
              }),
              choice('source', 'Manba', _sources),
            ] else ...[
              choice('type', 'Harakat turi', _movementTypes),
              choice('status', 'Holat', const {
                'done': 'Bajarildi',
                'cancelled': 'Bekor qilingan',
              }),
              TextButton(
                onPressed: () => date('created_at__date__gte'),
                child: Text(
                  'Boshlanish: ${values['created_at__date__gte'] ?? 'Tanlash'}',
                ),
              ),
              TextButton(
                onPressed: () => date('created_at__date__lte'),
                child: Text(
                  'Tugash: ${values['created_at__date__lte'] ?? 'Tanlash'}',
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: picking ? null : () => Navigator.pop(context, values),
            child: const Text('Qo‘llash'),
          ),
          TextButton(
            onPressed: picking
                ? null
                : () => Navigator.pop(context, <String, dynamic>{
                    if (widget.fixedProduct)
                      'product': widget.filters['product'],
                  }),
            child: const Text('Filtrlarni tozalash'),
          ),
        ],
      ),
    ),
  );
}

class _StockReferencePicker extends StatefulWidget {
  const _StockReferencePicker({required this.session, required this.product});
  final Cashier session;
  final bool product;

  @override
  State<_StockReferencePicker> createState() => _StockReferencePickerState();
}

class _StockReferencePickerState extends State<_StockReferencePicker> {
  final search = TextEditingController();
  int page = 1;
  late Future<Object?> result = load();
  Future<Object?> load() => widget.session.api.get(
    widget.product ? 'products/' : 'categories/',
    {'search': search.text.trim(), 'page': page, 'page_size': 30},
  );
  void reload({bool reset = false}) => setState(() {
    if (reset) page = 1;
    result = load();
  });

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.product ? 'Tovar tanlash' : 'Kategoriya tanlash'),
    content: SizedBox(
      width: 360,
      height: 360,
      child: Column(
        children: [
          TextField(
            controller: search,
            decoration: InputDecoration(
              labelText: 'Nom bo‘yicha qidirish',
              suffixIcon: IconButton(
                onPressed: () => reload(reset: true),
                icon: const Icon(Icons.search),
                tooltip: 'Qidirish',
              ),
            ),
            onSubmitted: (_) => reload(reset: true),
          ),
          Expanded(
            child: FutureBuilder<Object?>(
              future: result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return ListView(
                    children: [
                      Text('${snapshot.error}'),
                      TextButton(
                        onPressed: () => reload(),
                        child: const Text('Qayta urinish'),
                      ),
                    ],
                  );
                }
                final data = map(snapshot.data);
                return ListView(
                  children: [
                    ListTile(
                      title: const Text('Hammasi'),
                      onTap: () => Navigator.pop(context, <String, dynamic>{}),
                    ),
                    for (final row in rows(snapshot.data))
                      ListTile(
                        title: Text('${row['name']}'),
                        onTap: () => Navigator.pop(context, row),
                      ),
                    if (rows(snapshot.data).isEmpty) const Text('Topilmadi.'),
                    if (page > 1)
                      TextButton(
                        onPressed: () {
                          page--;
                          reload();
                        },
                        child: const Text('Oldingi'),
                      ),
                    if (data['next'] != null)
                      TextButton(
                        onPressed: () {
                          page++;
                          reload();
                        },
                        child: const Text('Keyingi'),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Bekor'),
      ),
    ],
  );
}
