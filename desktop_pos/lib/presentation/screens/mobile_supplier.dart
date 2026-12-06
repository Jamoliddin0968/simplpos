import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<void> showMobileAccountStatement(
  BuildContext context,
  Cashier session,
  String path,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _AccountStatement(session: session, path: path),
  ),
);

Future<void> editMobileSupplier(
  BuildContext context,
  Cashier session,
  Json? supplier,
) async {
  final fields = <String, String>{
    'name': 'Nomi',
    'contact_person': 'Aloqa uchun shaxs',
    'phone': 'Telefon',
    'inn': 'STIR',
    'address': 'Manzil',
    'note': 'Izoh',
  };
  final values = <String, String>{
    for (final name in fields.keys) name: '${supplier?[name] ?? ''}',
  };
  var active = supplier?['is_active'] != false;
  await formDialog<bool>(
    context,
    title: supplier == null ? 'Yangi ta’minotchi' : 'Ta’minotchini tahrirlash',
    content: (update, busy, _) => Column(
      children: [
        for (final field in fields.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: input(
              label: field.value,
              initial: values[field.key],
              enabled: !busy,
              keyboardType: field.key == 'phone' ? TextInputType.phone : null,
              change: (value) => values[field.key] = value,
            ),
          ),
        SwitchListTile(
          title: const Text('Faol'),
          value: active,
          onChanged: busy
              ? null
              : (value) {
                  active = value;
                  update();
                },
        ),
      ],
    ),
    save: () async {
      if (values['name']!.trim().isEmpty) {
        throw const FormatException('Ta’minotchi nomini kiriting.');
      }
      final body = <String, Object?>{
        for (final entry in values.entries) entry.key: entry.value.trim(),
        'is_active': active,
      };
      final id = supplier?['id'];
      if (id == null) {
        await session.api.post('suppliers/', body);
      } else {
        await session.api.request('PATCH', 'suppliers/$id/', body: body);
      }
      return true;
    },
  );
}

class MobileSupplier extends StatefulWidget {
  const MobileSupplier({
    super.key,
    required this.session,
    required this.supplier,
  });

  final Cashier session;
  final Json supplier;

  @override
  State<MobileSupplier> createState() => _MobileSupplierState();
}

class _MobileSupplierState extends State<MobileSupplier> {
  late Future<Json> result = load();
  bool paymentOpen = false;
  bool get canManage => widget.session.can('supplier.manage');
  String get path => 'suppliers/${widget.supplier['id']}/';

  Future<Json> load() async => map(await widget.session.api.get(path));

  void reload() => setState(() {
    result = load();
  });

  Future<void> pay(Json supplier) async {
    final session = widget.session;
    final data = await Future.wait([
      session.api.list('payment-methods/', {'is_active': true}),
      session.api.list('purchases/', {
        'supplier': supplier['id'],
        'status': 'received',
      }),
    ]);
    if (!mounted) return;
    final methods = data[0].where((row) => row['is_active'] == true).toList();
    if (methods.isEmpty) {
      throw const PosError('Faol to‘lov usuli yo‘q.');
    }
    final invoices = [
      {'id': 0, 'name': 'Umumiy to‘lov'},
      for (final row in data[1]) {'id': row['id'], 'name': row['number']},
    ];
    var amount = '';
    var note = '';
    Object? method = methods.first['id'];
    Object? invoice = 0;
    var uncertain = false;
    await formDialog<bool>(
      context,
      title: 'Ta’minotchiga to‘lov',
      submitLabel: 'To‘lovni saqlash',
      content: (_, busy, _) => Column(
        children: [
          info('Qarz', '${money(supplier['debt_balance'])} so‘m'),
          const SizedBox(height: 12),
          AbsorbPointer(
            absorbing: busy || uncertain,
            child: Column(
              children: [
                select(
                  methods,
                  method,
                  (value) => method = value,
                  label: 'To‘lov usuli',
                ),
                const SizedBox(height: 12),
                select(
                  invoices,
                  invoice,
                  (value) => invoice = value,
                  label: 'Kirim',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          input(
            label: 'Summa',
            enabled: !busy && !uncertain,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            change: (value) => amount = value,
          ),
          const SizedBox(height: 12),
          input(
            label: 'Izoh',
            enabled: !busy && !uncertain,
            change: (value) => note = value,
          ),
          const SizedBox(height: 8),
          Text(
            session.active
                ? 'Smena #${session.shiftId} hisobiga yoziladi'
                : 'To‘lov smenaga bog‘lanmaydi',
          ),
        ],
      ),
      save: () async {
        const checkHistory = PosError(
          'To‘lov javobi kelmadi. Qayta yuborishdan oldin tarixni tekshiring.',
        );
        if (uncertain) throw checkHistory;
        final value = num.tryParse(
          amount.replaceAll(' ', '').replaceAll(',', '.'),
        );
        if (value == null ||
            !value.isFinite ||
            value > 999999999999.99 ||
            minor(value) <= 0 ||
            method == null) {
          throw const PosError('Musbat summa va to‘lov usulini kiriting.');
        }
        try {
          await session.api.post('${path}pay/', {
            'payment_method': method,
            'purchase': invoice == 0 ? null : invoice,
            'amount': decimal(minor(value)),
            'shift': session.active ? session.shiftId : null,
            'note': note.trim(),
          });
        } catch (error) {
          uncertain =
              error is! PosError ||
              error.status == null ||
              error.status! >= 500;
          if (uncertain) throw checkHistory;
          rethrow;
        }
        return true;
      },
    );
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ta’minotchi kartasi')),
    body: SafeArea(
      child: FutureBuilder<Json>(
        future: result,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: OutlinedButton(
                onPressed: reload,
                child: const Text('Qayta urinish'),
              ),
            );
          }
          final supplier = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${supplier['name']}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              info('Qarz', '${money(supplier['debt_balance'])} so‘m'),
              info('Holati', supplier['is_active'] == true ? 'Faol' : 'Nofaol'),
              info('Aloqa uchun shaxs', supplier['contact_person']),
              info('Telefon', supplier['phone']),
              info('STIR', supplier['inn']),
              info('Manzil', supplier['address']),
              info('Izoh', supplier['note']),
              if (widget.session.can('supplier.payment')) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Ta’minotchiga to‘lov'),
                  onPressed: paymentOpen
                      ? null
                      : () async {
                          setState(() => paymentOpen = true);
                          try {
                            await pay(supplier);
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text('$error')));
                            }
                          } finally {
                            if (mounted) setState(() => paymentOpen = false);
                          }
                        },
                ),
              ],
              if (canManage) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Tahrirlash'),
                  onPressed: () async {
                    await editMobileSupplier(context, widget.session, supplier);
                    if (mounted) reload();
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Hisob-kitob tarixi'),
                  onPressed: () => showMobileAccountStatement(
                    context,
                    widget.session,
                    '${path}statement/',
                  ),
                ),
                TextButton(
                  onPressed: paymentOpen
                      ? null
                      : () async {
                          final accepted = await confirm(
                            context,
                            'Ta’minotchini o‘chirasizmi?',
                            'O‘chirish',
                          );
                          if (!accepted || !context.mounted) return;
                          try {
                            await widget.session.api.request('DELETE', path);
                            if (context.mounted) Navigator.pop(context);
                          } catch (error) {
                            if (context.mounted) toast(context, error);
                          }
                        },
                  child: const Text('Ta’minotchini o‘chirish'),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _AccountStatement extends StatefulWidget {
  const _AccountStatement({required this.session, required this.path});
  final Cashier session;
  final String path;

  @override
  State<_AccountStatement> createState() => _AccountStatementState();
}

class _AccountStatementState extends State<_AccountStatement> {
  DateTimeRange? range;
  late Future<Json> result = load();

  Future<Json> load() async => map(
    await widget.session.api.get(widget.path, {
      if (range case final dates?) ...{
        'date_from': isoDate(dates.start),
        'date_to': isoDate(dates.end),
      },
    }),
  );

  void reload() => setState(() {
    result = load();
  });

  Future<void> filter() async {
    final now = DateTime.now();
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: range,
    );
    if (!mounted || dates == null) return;
    setState(() {
      range = dates;
      result = load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hisob-kitob tarixi')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: filter,
                  icon: const Icon(Icons.date_range),
                  label: Text(
                    range == null
                        ? 'Davrni tanlash'
                        : '${isoDate(range!.start)} — ${isoDate(range!.end)}',
                  ),
                ),
                if (range != null)
                  TextButton(
                    onPressed: () {
                      range = null;
                      reload();
                    },
                    child: const Text('Tozalash'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<Json>(
              future: result,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: OutlinedButton(
                      onPressed: reload,
                      child: const Text('Qayta urinish'),
                    ),
                  );
                }
                final statement = snapshot.data!;
                final entries = rows(statement['rows']);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    info(
                      'Boshlang‘ich qoldiq',
                      '${money(statement['opening_balance'])} so‘m',
                    ),
                    info('Debet', '${money(statement['debit'])} so‘m'),
                    info('Kredit', '${money(statement['credit'])} so‘m'),
                    info(
                      'Yakuniy qoldiq',
                      '${money(statement['closing_balance'])} so‘m',
                      strong: true,
                    ),
                    if (entries.isEmpty)
                      const ListTile(title: Text('Harakatlar yo‘q')),
                    for (final row in entries)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${money(row['amount'])} so‘m'),
                        subtitle: Text(
                          [
                            timeText(row['created_at']),
                            if ('${row['note'] ?? ''}'.isNotEmpty)
                              '${row['note']}',
                          ].join(' · '),
                        ),
                        trailing: Text('${money(row['balance_after'])} so‘m'),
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

Future<void> showMobileSupplierPayment(
  BuildContext context,
  Cashier session,
  Json payment,
) async {
  final id = payment['id'];
  final path = 'supplier-payments/$id/';
  final detail = map(await session.api.get(path));
  if (!context.mounted) return;
  final cancel = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text('${detail['number']}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            info('Ta’minotchi', detail['supplier_name']),
            info('Summa', '${money(detail['amount'])} so‘m', strong: true),
            info('To‘lov usuli', detail['payment_method_name']),
            info('Holati', statusName(detail['status'])),
            info('Kirim', detail['purchase_number'] ?? 'Umumiy to‘lov'),
            info('Smena', detail['shift']),
            info('Xodim', detail['paid_by_name']),
            info('Sana', timeText(detail['created_at'])),
            info('Izoh', detail['note']),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Yopish'),
        ),
        if (session.can('supplier.payment') && detail['status'] == 'active')
          OutlinedButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('To‘lovni bekor qilish'),
          ),
      ],
    ),
  );
  if (cancel != true || !context.mounted) return;
  var reason = '';
  await formDialog<bool>(
    context,
    title: 'To‘lovni bekor qilish',
    submitLabel: 'Bekor qilishni tasdiqlash',
    danger: true,
    content: (_, busy, _) => input(
      label: 'Sabab',
      enabled: !busy,
      change: (value) => reason = value,
    ),
    save: () async {
      if (reason.trim().isEmpty) throw const PosError('Sababni kiriting.');
      await session.api.post('${path}cancel/', {'reason': reason.trim()});
      return true;
    },
  );
}
