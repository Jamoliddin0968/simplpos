import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileManagementFilterKind {
  sales,
  customers,
  purchases,
  shifts,
  saleReturns,
}

Future<Json?> showMobileManagementFilters(
  BuildContext context,
  Cashier session,
  MobileManagementFilterKind kind, {
  Json filters = const {},
}) => showModalBottomSheet<Json>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: 0.94,
    child: _ManagementFilters(session: session, kind: kind, filters: filters),
  ),
);

class _Reference {
  const _Reference(this.key, this.label, this.path, this.permission, this.name);
  final String key, label, path, permission, name;
}

class _ManagementFilters extends StatefulWidget {
  const _ManagementFilters({
    required this.session,
    required this.kind,
    required this.filters,
  });
  final Cashier session;
  final MobileManagementFilterKind kind;
  final Json filters;

  @override
  State<_ManagementFilters> createState() => _ManagementFiltersState();
}

class _ManagementFiltersState extends State<_ManagementFilters> {
  late Json values = {...widget.filters};
  final labels = <String, String>{};

  bool get customers => widget.kind == MobileManagementFilterKind.customers;
  List<String> get dateKeys => switch (widget.kind) {
    MobileManagementFilterKind.sales => ['date_from', 'date_to'],
    MobileManagementFilterKind.shifts => [
      'opened_at__date__gte',
      'opened_at__date__lte',
    ],
    _ => ['created_at__date__gte', 'created_at__date__lte'],
  };

  List<_Reference> get fields {
    final cashier = widget.session.can('user.manage')
        ? const _Reference(
            'cashier',
            'Kassir',
            'users/',
            'user.manage',
            'full_name',
          )
        : const _Reference(
            'cashier',
            'Kassir',
            'users/cashiers/',
            'product.view',
            'full_name',
          );
    return switch (widget.kind) {
      MobileManagementFilterKind.sales => [
        const _Reference(
          'shift',
          'Smena',
          'shifts/',
          'report.cashier',
          'cash_register_name',
        ),
        const _Reference(
          'customer',
          'Mijoz',
          'customers/',
          'sale.create',
          'full_name',
        ),
        cashier,
        const _Reference(
          'shift__cash_register',
          'Kassa',
          'cash-registers/',
          'shift.open',
          'name',
        ),
      ],
      MobileManagementFilterKind.customers => [
        const _Reference(
          'price_type',
          'Narx turi',
          'price-types/',
          'product.view',
          'name',
        ),
      ],
      MobileManagementFilterKind.purchases => [
        const _Reference(
          'supplier',
          'Ta’minotchi',
          'suppliers/',
          'purchase.create',
          'name',
        ),
      ],
      MobileManagementFilterKind.shifts => [
        const _Reference(
          'cash_register',
          'Kassa',
          'cash-registers/',
          'shift.open',
          'name',
        ),
      ],
      MobileManagementFilterKind.saleReturns => [
        const _Reference(
          'shift',
          'Smena',
          'shifts/',
          'report.cashier',
          'cash_register_name',
        ),
        const _Reference('user', 'Xodim', 'users/', 'user.manage', 'full_name'),
      ],
    };
  }

  List<Json> get statuses => switch (widget.kind) {
    MobileManagementFilterKind.sales => const [
      {'id': 'completed', 'name': 'Yakunlangan'},
      {'id': 'partially_returned', 'name': 'Qisman qaytarilgan'},
      {'id': 'returned', 'name': 'Qaytarilgan'},
      {'id': 'cancelled', 'name': 'Bekor qilingan'},
    ],
    MobileManagementFilterKind.purchases => const [
      {'id': 'draft', 'name': 'Qoralama'},
      {'id': 'received', 'name': 'Qabul qilingan'},
      {'id': 'cancelled', 'name': 'Bekor qilingan'},
    ],
    MobileManagementFilterKind.shifts => const [
      {'id': 'open', 'name': 'Ochiq'},
      {'id': 'closed', 'name': 'Yopiq'},
    ],
    _ => const [],
  };

  DateTimeRange? get range {
    final start = DateTime.tryParse('${values[dateKeys[0]] ?? ''}');
    final end = DateTime.tryParse('${values[dateKeys[1]] ?? ''}');
    if (start == null || end == null) return null;
    return DateTimeRange(start: start, end: end);
  }

  Future<void> chooseDate() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: range,
    );
    if (!mounted || selected == null) return;
    setState(() {
      values[dateKeys[0]] = isoDate(selected.start);
      values[dateKeys[1]] = isoDate(selected.end);
    });
  }

  Future<void> pick(_Reference reference) async {
    final selected = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _FilterPicker(session: widget.session, reference: reference),
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      values[reference.key] = selected['id'];
      labels[reference.key] = _label(reference, selected);
    });
  }

  Widget boolField(String key, String label, String yes, String no) {
    final current = values[key];
    final selected = current == true || current == 'true'
        ? 'true'
        : current == false || current == 'false'
        ? 'false'
        : '';
    return select(
      [
        {'id': '', 'name': 'Barchasi'},
        {'id': 'true', 'name': yes},
        {'id': 'false', 'name': no},
      ],
      selected,
      (value) {
        setState(() {
          if (value == '') {
            values.remove(key);
          } else {
            values[key] = value == 'true';
          }
        });
      },
      label: label,
    );
  }

  void apply() {
    for (final field in fields) {
      final value = '${values[field.key] ?? ''}'.trim();
      if (value.isEmpty) {
        values.remove(field.key);
      } else if ((int.tryParse(value) ?? 0) < 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${field.label} ID musbat butun son bo‘lishi kerak.'),
          ),
        );
        return;
      }
    }
    Navigator.pop(context, values);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ro‘yxat filtrlari')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (statuses.isNotEmpty) ...[
            select(
              [
                {'id': '', 'name': 'Barcha holatlar'},
                ...statuses,
              ],
              values['status'] ?? '',
              (value) => setState(() {
                if (value == '') {
                  values.remove('status');
                } else {
                  values['status'] = value;
                }
              }),
              label: 'Holati',
            ),
            const SizedBox(height: 16),
          ],
          if (!customers) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.date_range),
              label: Text(
                range == null
                    ? 'Davrni tanlash'
                    : '${isoDate(range!.start)} — ${isoDate(range!.end)}',
              ),
              onPressed: chooseDate,
            ),
            if (values.containsKey(dateKeys[0]) ||
                values.containsKey(dateKeys[1]))
              TextButton(
                onPressed: () => setState(() {
                  values.remove(dateKeys[0]);
                  values.remove(dateKeys[1]);
                }),
                child: const Text('Davrni tozalash'),
              ),
            const SizedBox(height: 16),
          ],
          if (customers) ...[
            boolField('is_active', 'Holati', 'Faol', 'Nofaol'),
            const SizedBox(height: 16),
          ],
          for (final field in fields) ...[
            if (widget.session.can(field.permission))
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => pick(field),
                      child: Text(
                        '${field.label} · ${labels[field.key] ?? (values[field.key] == null ? 'Barchasi' : '#${values[field.key]}')}',
                      ),
                    ),
                  ),
                  if (values[field.key] != null)
                    IconButton(
                      tooltip: '${field.label} filtrini tozalash',
                      onPressed: () => setState(() {
                        values.remove(field.key);
                        labels.remove(field.key);
                      }),
                      icon: const Icon(Icons.clear),
                    ),
                ],
              )
            else
              input(
                initial: '${values[field.key] ?? ''}',
                label: '${field.label} ID',
                keyboardType: TextInputType.number,
                change: (value) => values[field.key] = value,
              ),
            const SizedBox(height: 16),
          ],
          if (customers || widget.kind == MobileManagementFilterKind.sales) ...[
            boolField(
              'has_debt',
              'Qarz',
              'Qarzdorlar',
              customers ? 'Qarzi yo‘q' : 'Barchasi',
            ),
            const SizedBox(height: 16),
            boolField('overdue', 'Qarz muddati', 'Muddati o‘tgan', 'Barchasi'),
          ],
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, <String, dynamic>{}),
              child: const Text('Tozalash'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: apply,
              child: const Text('Qo‘llash'),
            ),
          ),
        ],
      ),
    ),
  );
}

String _label(_Reference reference, Json row) {
  final name = '${row[reference.name] ?? row['username'] ?? row['name'] ?? ''}';
  return reference.path == 'shifts/' ? '#${row['id']} · $name' : name;
}

class _FilterPicker extends StatefulWidget {
  const _FilterPicker({required this.session, required this.reference});
  final Cashier session;
  final _Reference reference;

  @override
  State<_FilterPicker> createState() => _FilterPickerState();
}

class _FilterPickerState extends State<_FilterPicker> {
  final search = TextEditingController();
  int page = 1;
  late Future<Object?> result = load();

  Future<Object?> load() async {
    if (!widget.session.can(widget.reference.permission)) return null;
    return widget.session.api.get(widget.reference.path, {
      'search': search.text.trim(),
      'page': page,
      'page_size': 30,
    });
  }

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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.reference.label)),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: search,
              decoration: InputDecoration(
                labelText: 'Qidirish',
                suffixIcon: IconButton(
                  tooltip: 'Qidirish',
                  onPressed: () => reload(reset: true),
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => reload(reset: true),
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
                    child: OutlinedButton(
                      onPressed: () => reload(),
                      child: const Text('Qayta urinish'),
                    ),
                  );
                }
                final entries = rows(snapshot.data);
                final data = map(snapshot.data);
                final filtered = snapshot.data is List
                    ? entries
                          .where(
                            (row) => _label(widget.reference, row)
                                .toLowerCase()
                                .contains(search.text.trim().toLowerCase()),
                          )
                          .toList()
                    : entries;
                return Column(
                  children: [
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('Ro‘yxat bo‘sh'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final row = filtered[index];
                                return ListTile(
                                  title: Text(_label(widget.reference, row)),
                                  subtitle: Text('ID ${row['id']}'),
                                  onTap: () => Navigator.pop(context, row),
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
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text('$page-sahifa'),
                          ),
                          Expanded(
                            child: OutlinedButton(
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
}
