import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'mobile_sale_detail.dart';

Future<void> showMobileCustomerSales(
  BuildContext context,
  Cashier session,
  int customerId, {
  String? customerName,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileCustomerSales(
      session: session,
      customerId: customerId,
      customerName: customerName,
    ),
  ),
);

class MobileCustomerSales extends StatefulWidget {
  const MobileCustomerSales({
    super.key,
    required this.session,
    required this.customerId,
    this.customerName,
  });

  final Cashier session;
  final int customerId;
  final String? customerName;

  @override
  State<MobileCustomerSales> createState() => _MobileCustomerSalesState();
}

class _MobileCustomerSalesState extends State<MobileCustomerSales> {
  final search = TextEditingController();
  Json filters = {};
  int page = 1;
  late Future<Object?> result = load();

  bool get allowed => widget.session.can('sale.create');

  Future<Object?> load() async {
    if (!allowed) return null;
    return widget.session.api.get('sales/', {
      ...filters,
      'customer': widget.customerId,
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
      builder: (_) => _SalesFilters(session: widget.session, filters: filters),
    );
    if (!mounted || selected == null) return;
    filters = selected;
    reload(reset: true);
  }

  Future<void> open(Json sale) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MobileSaleDetail(session: widget.session, id: sale['id'] as int),
      ),
    );
    if (mounted) reload();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Mijoz xaridlari'),
      actions: [
        IconButton(
          onPressed: allowed ? () => reload() : null,
          tooltip: 'Yangilash',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: !allowed
        ? const Center(child: Text('Bu bo‘lim uchun ruxsat yo‘q.'))
        : SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.customerName != null)
                        Text(
                          widget.customerName!,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      TextField(
                        controller: search,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          labelText: 'Chek raqami',
                          suffixIcon: IconButton(
                            tooltip: 'Qidirish',
                            onPressed: () => reload(reset: true),
                            icon: const Icon(Icons.search),
                          ),
                        ),
                        onSubmitted: (_) => reload(reset: true),
                      ),
                      if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: filter,
                              icon: const Icon(Icons.filter_list),
                              label: Text(
                                filters.isEmpty
                                    ? 'Filtrlar'
                                    : 'Filtrlar · ${filters.length}',
                              ),
                            ),
                            if (filters.isNotEmpty)
                              TextButton(
                                onPressed: () {
                                  filters = {};
                                  reload(reset: true);
                                },
                                child: const Text('Tozalash'),
                              ),
                          ],
                        ),
                        if (!widget.session.can('sale.view_all'))
                          const Text(
                            'Siz rasmiylashtirgan sotuvlar ko‘rsatiladi.',
                          ),
                      ],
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
                                OutlinedButton(
                                  onPressed: () => reload(),
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final entries = rows(snapshot.data);
                      final next = map(snapshot.data)['next'] != null;
                      return Column(
                        children: [
                          Expanded(
                            child: entries.isEmpty
                                ? const Center(child: Text('Xaridlar yo‘q.'))
                                : ListView.builder(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    itemCount: entries.length,
                                    itemBuilder: (context, index) {
                                      final sale = entries[index];
                                      final discount =
                                          number(sale['items_discount']) +
                                          number(sale['receipt_discount']);
                                      return Card(
                                        child: ListTile(
                                          title: Text(
                                            '${sale['number']} · ${money(sale['total_amount'])} so‘m',
                                          ),
                                          subtitle: Text(
                                            [
                                              '${timeText(sale['created_at'])} · ${statusName(sale['status'])}',
                                              '${sale['cash_register_name'] ?? '—'} · ${sale['cashier_name'] ?? '—'}',
                                              'To‘langan: ${money(sale['paid_amount'])} so‘m',
                                              if (number(
                                                    sale['debt_remaining'],
                                                  ) >
                                                  0)
                                                'Qarz: ${money(sale['debt_remaining'])} so‘m${sale['debt_due_date'] == null ? '' : ' · ${sale['debt_due_date']}'}',
                                              if (discount > 0)
                                                'Chegirma: ${money(discount)} so‘m',
                                            ].join('\n'),
                                          ),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => open(sale),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: page > 1
                                        ? () {
                                            page--;
                                            reload();
                                          }
                                        : null,
                                    child: const Text('Oldingi'),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text('$page-sahifa'),
                                ),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: next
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
}

class _SalesFilters extends StatefulWidget {
  const _SalesFilters({required this.session, required this.filters});
  final Cashier session;
  final Json filters;

  @override
  State<_SalesFilters> createState() => _SalesFiltersState();
}

class _SalesFiltersState extends State<_SalesFilters> {
  late String status = '${widget.filters['status'] ?? ''}';
  late String ordering = '${widget.filters['ordering'] ?? '-created_at'}';
  late bool debt = widget.filters['has_debt'] == true;
  late bool overdue = widget.filters['overdue'] == true;
  late Json? cashier = widget.filters['cashier'] == null
      ? null
      : {
          'id': widget.filters['cashier'],
          'full_name': '#${widget.filters['cashier']}',
        };
  late DateTimeRange? period = widget.filters['date_from'] == null
      ? null
      : DateTimeRange(
          start: DateTime.parse(widget.filters['date_from'] as String),
          end: DateTime.parse(widget.filters['date_to'] as String),
        );

  Future<void> chooseCashier() async {
    final selected = await showDialog<Json>(
      context: context,
      builder: (dialog) => WorkDialog(
        title: const Text('Kassirni tanlang'),
        content: SizedBox(
          width: 400,
          height: 320,
          child: SearchResults(
            search: (query) async {
              final entries = await widget.session.api.list('users/cashiers/');
              final needle = query.trim().toLowerCase();
              return entries
                  .where(
                    (row) => '${row['full_name']} ${row['username']}'
                        .toLowerCase()
                        .contains(needle),
                  )
                  .toList();
            },
            label: (row) => '${row['full_name']}',
            hint: 'Kassir ismi',
            onPick: (row) => Navigator.pop(dialog, row),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Bekor'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) setState(() => cashier = selected);
  }

  Future<void> choosePeriod() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: period,
    );
    if (selected != null && mounted) setState(() => period = selected);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Xarid filtrlari',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: status,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Holati'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Barchasi')),
                for (final value in [
                  'completed',
                  'partially_returned',
                  'returned',
                  'cancelled',
                ])
                  DropdownMenuItem(
                    value: value,
                    child: Text(statusName(value)),
                  ),
              ],
              onChanged: (value) => setState(() => status = value ?? ''),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: ordering,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tartiblash'),
              items: const [
                DropdownMenuItem(
                  value: '-created_at',
                  child: Text('Yangi sotuvlar avval'),
                ),
                DropdownMenuItem(
                  value: 'created_at',
                  child: Text('Eski sotuvlar avval'),
                ),
                DropdownMenuItem(
                  value: '-total_amount',
                  child: Text('Katta summa avval'),
                ),
                DropdownMenuItem(
                  value: 'total_amount',
                  child: Text('Kichik summa avval'),
                ),
              ],
              onChanged: (value) => setState(() => ordering = value!),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Qarzi bor'),
              value: debt,
              onChanged: (value) => setState(() => debt = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Muddati o‘tgan'),
              value: overdue,
              onChanged: (value) => setState(() => overdue = value),
            ),
            if (widget.session.can('product.view')) ...[
              OutlinedButton(
                onPressed: chooseCashier,
                child: Text('${cashier?['full_name'] ?? 'Kassirni tanlash'}'),
              ),
              if (cashier != null)
                TextButton(
                  onPressed: () => setState(() => cashier = null),
                  child: const Text('Kassirni tozalash'),
                ),
            ],
            OutlinedButton.icon(
              onPressed: choosePeriod,
              icon: const Icon(Icons.date_range),
              label: Text(
                period == null
                    ? 'Davrni tanlash'
                    : '${isoDate(period!.start)} — ${isoDate(period!.end)}',
              ),
            ),
            if (period != null)
              TextButton(
                onPressed: () => setState(() => period = null),
                child: const Text('Davrni tozalash'),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, <String, dynamic>{
                if (status.isNotEmpty) 'status': status,
                'ordering': ordering,
                if (cashier != null) 'cashier': cashier!['id'],
                if (debt) 'has_debt': true,
                if (overdue) 'overdue': true,
                if (period case final dates?) ...{
                  'date_from': isoDate(dates.start),
                  'date_to': isoDate(dates.end),
                },
              }),
              child: const Text('Qo‘llash'),
            ),
          ],
        ),
      ),
    ),
  );
}
