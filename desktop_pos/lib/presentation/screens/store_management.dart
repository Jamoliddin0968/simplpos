import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/receipts.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'store_operations.dart';

class StoreManagement extends StatelessWidget {
  const StoreManagement({
    super.key,
    required this.session,
    required this.onSignOut,
    this.onCashier,
  });

  final Cashier session;
  final VoidCallback onSignOut;
  final VoidCallback? onCashier;

  @override
  Widget build(BuildContext context) {
    final operations = StoreOperations(session);
    final sales = session.can('sale.create') && session.can('sale.view_all');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Boshqaruv'),
        actions: [
          if (onCashier != null)
            TextButton.icon(
              onPressed: onCashier,
              icon: const Icon(Icons.point_of_sale),
              label: const Text('Kassa'),
            ),
          IconButton(
            onPressed: onSignOut,
            tooltip: 'Chiqish',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${session.user?['full_name'] ?? session.user?['username'] ?? ''}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            if (session.can('report.sales')) AsyncDashboard(session: session),
            if (session.can('product.view'))
              _tile(
                context,
                'Tovarlar va qoldiq',
                Icons.inventory_2_outlined,
                'products/',
                (row) => '${row['name']}',
                (row) =>
                    '${row['stock_quantity']} ${row['unit_name']} · ${money(row['retail_price'])} so‘m',
                create: session.can('product.manage')
                    ? operations.product
                    : null,
                details: session.can('product.manage')
                    ? operations.product
                    : null,
              ),
            if (sales)
              _tile(
                context,
                'Sotuvlar',
                Icons.receipt_long_outlined,
                'sales/',
                (row) => '${row['number']}',
                (row) =>
                    '${money(row['total_amount'])} so‘m · ${timeText(row['created_at'])}',
                details: (context, row) async {
                  final sale = await session.api.sale(row!['id'] as int);
                  final store = map(await session.api.get('settings/'));
                  if (context.mounted) await showReceipt(context, store, sale);
                },
              ),
            if (session.can('sale.return'))
              _tile(
                context,
                'Qaytarishlar',
                Icons.undo,
                'sale-returns/',
                (row) => '${row['number']}',
                (row) => '${money(row['total_amount'])} so‘m',
              ),
            if (session.can('report.cashier'))
              _tile(
                context,
                'Smenalar',
                Icons.point_of_sale,
                'shifts/',
                (row) => 'Smena #${row['id']}',
                (row) =>
                    '${row['cash_register_name'] ?? ''} · ${statusName(row['status'])} · ${timeText(row['opened_at'])}',
                search: false,
              ),
            if (session.can('sale.create') && session.can('customer.manage'))
              _tile(
                context,
                'Mijozlar va qarzlar',
                Icons.people_outline,
                'customers/',
                (row) => '${row['full_name']}',
                (row) => '${row['phone']} · ${money(row['debt_balance'])} so‘m',
                filters: const {'has_debt': true},
              ),
            if (session.can('purchase.create'))
              _tile(
                context,
                'Kirimlar',
                Icons.local_shipping_outlined,
                'purchases/',
                (row) => '${row['number']} · ${row['supplier_name']}',
                (row) =>
                    '${statusName(row['status'])} · ${money(row['total_amount'])} so‘m',
                create: operations.purchase,
                details: operations.purchase,
              ),
            if (session.can('inventory.manage'))
              _tile(
                context,
                'Inventarizatsiyalar',
                Icons.fact_check_outlined,
                'inventories/',
                (row) => '${row['number']}',
                (row) =>
                    '${statusName(row['status'])} · ${row['items_count']} qator',
                search: false,
                create: operations.inventory,
                details: operations.inventory,
              ),
            if (session.can('write_off.create'))
              _tile(
                context,
                'Hisobdan chiqarish',
                Icons.remove_circle_outline,
                'write-offs/',
                (row) => '${row['number']}',
                (row) =>
                    '${statusName(row['status'])} · ${money(row['total_amount'])} so‘m',
                create: operations.writeOff,
                details: operations.writeOff,
              ),
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    String title,
    IconData icon,
    String path,
    String Function(Json) label,
    String Function(Json) description, {
    bool search = true,
    Json filters = const {},
    RecordAction? create,
    RecordAction? details,
  }) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ManagementList(
            session: session,
            title: title,
            path: path,
            label: label,
            description: description,
            search: search,
            filters: filters,
            create: create,
            details: details,
          ),
        ),
      ),
    ),
  );
}

typedef RecordAction = Future<void> Function(BuildContext, Json?);

class AsyncDashboard extends StatefulWidget {
  const AsyncDashboard({super.key, required this.session});
  final Cashier session;

  @override
  State<AsyncDashboard> createState() => _AsyncDashboardState();
}

class _AsyncDashboardState extends State<AsyncDashboard> {
  late Future<Object?> report = widget.session.api.get('reports/dashboard/');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: report,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return ListTile(
          title: Text('${snapshot.error}'),
          trailing: IconButton(
            onPressed: () => setState(
              () => report = widget.session.api.get('reports/dashboard/'),
            ),
            tooltip: 'Qayta urinish',
            icon: const Icon(Icons.refresh),
          ),
        );
      }
      final data = map(snapshot.data);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Bugungi savdo'),
              Text(
                '${money(map(data['today'])['total'])} so‘m',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const Divider(),
              info('Cheklar', map(data['today'])['count']),
              if (data.containsKey('today_gross_profit'))
                info(
                  'Yalpi foyda',
                  '${money(data['today_gross_profit'])} so‘m',
                ),
              info(
                'Oy boshidan savdo',
                '${money(map(data['month'])['total'])} so‘m',
              ),
              info('Mijozlar qarzi', '${money(data['debtors_total'])} so‘m'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(
                    () => report = widget.session.api.get('reports/dashboard/'),
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Yangilash'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class ManagementList extends StatefulWidget {
  const ManagementList({
    super.key,
    required this.session,
    required this.title,
    required this.path,
    required this.label,
    required this.description,
    required this.search,
    required this.filters,
    this.create,
    this.details,
  });

  final Cashier session;
  final String title, path;
  final String Function(Json) label, description;
  final bool search;
  final Json filters;
  final RecordAction? create, details;

  @override
  State<ManagementList> createState() => _ManagementListState();
}

class _ManagementListState extends State<ManagementList> {
  int page = 1;
  String query = '';
  bool busy = false;
  late Future<Object?> result = load();

  Future<Object?> load() => widget.session.api.get(widget.path, {
    ...widget.filters,
    'page_size': 30,
    'page': page,
    'search': query,
  });

  void reload() => setState(() => result = load());

  Future<void> run(RecordAction action, Json? row) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action(context, row);
    } catch (error) {
      if (mounted) toast(context, error);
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 4,
      title: Text(
        widget.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      actions: [
        IconButton(
          onPressed: busy ? null : reload,
          tooltip: 'Yangilash',
          icon: const Icon(Icons.refresh),
        ),
        if (widget.create case final create?)
          IconButton(
            onPressed: busy ? null : () => run(create, null),
            tooltip: 'Yangi',
            icon: const Icon(Icons.add),
          ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (widget.search)
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Qidirish',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (value) {
                  query = value.trim();
                  page = 1;
                  reload();
                },
              ),
            ),
          Expanded(
            child: FutureBuilder(
              future: result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('${snapshot.error}'),
                    ),
                  );
                }
                final entries = rows(snapshot.data);
                if (entries.isEmpty) {
                  return const Center(child: Text('Ro‘yxat bo‘sh'));
                }
                final next = map(snapshot.data)['next'] != null;
                return ListView(
                  children: [
                    for (final row in entries)
                      ListTile(
                        title: Text(widget.label(row)),
                        subtitle: Text(widget.description(row)),
                        onTap: busy || widget.details == null
                            ? null
                            : () => run(widget.details!, row),
                        trailing: widget.details == null
                            ? null
                            : const Icon(Icons.chevron_right),
                      ),
                    if (page > 1 || next)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: page == 1
                                ? null
                                : () {
                                    page--;
                                    reload();
                                  },
                            tooltip: 'Oldingi sahifa',
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text('$page'),
                          IconButton(
                            onPressed: !next
                                ? null
                                : () {
                                    page++;
                                    reload();
                                  },
                            tooltip: 'Keyingi sahifa',
                            icon: const Icon(Icons.chevron_right),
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

String statusName(Object? status) =>
    const {
      'draft': 'Qoralama',
      'open': 'Ochiq',
      'closed': 'Yopiq',
      'received': 'Qabul qilingan',
      'approved': 'Tasdiqlangan',
      'counting': 'Sanalmoqda',
      'completed': 'Yakunlangan',
      'cancelled': 'Bekor qilingan',
    }[status] ??
    '${status ?? ''}';
