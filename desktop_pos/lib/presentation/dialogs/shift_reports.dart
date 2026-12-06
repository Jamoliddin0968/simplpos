import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/dialogs/receipts.dart';

Future<void> history(BuildContext context, Cashier session) async {
  final history = await session.api.shiftSales(session.shiftId);
  if (!context.mounted) return;
  final choice = await showDialog<int>(
    context: context,
    builder: (context) => WorkDialog(
      title: const Text('Smenadagi cheklar'),
      content: SizedBox(
        width: 600,
        height: 400,
        child: history.isEmpty
            ? const Center(child: Text('Cheklar yo‘q'))
            : ListView.separated(
                itemCount: history.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final row = history[index];
                  return ListTile(
                    title: Text(
                      '${row['number']}  ·  ${money(row['total_amount'])} so‘m',
                    ),
                    subtitle: Text(
                      '${timeText(row['created_at'])}  ·  ${row['customer_name'] ?? '—'}',
                    ),
                    trailing: row['status'] == 'cancelled'
                        ? const Text('bekor')
                        : minor(row['debt_amount']) > 0
                        ? const Text('nasiya')
                        : null,
                    onTap: () => Navigator.pop(context, row['id']),
                  );
                },
              ),
      ),
      actions: [action('Yopish', () => Navigator.pop(context))],
    ),
  );
  if (choice == null) return;
  final sale = await session.api.sale(choice);
  if (context.mounted) await showReceipt(context, session.store, sale);
}

Future<void> shiftReport(
  BuildContext context,
  Cashier session, {
  bool close = false,
  int? shiftId,
}) async {
  final id = shiftId ?? session.shiftId;
  final report = await session.api.shiftReport(id);
  if (!context.mounted) return;
  if (!close) {
    await showReport(context, report);
    return;
  }
  if (report['offline_active'] == true) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Oflayn smena faol'),
        content: const Text(
          'Smenani yopish uchun oflayn kassada savdolarni sinxronlang '
          'va oflayn rejimni yakunlang.',
        ),
        actions: [action('Tushunarli', () => Navigator.pop(context))],
      ),
    );
    return;
  }
  final android = defaultTargetPlatform == TargetPlatform.android;
  final syncedCount = number(report['offline_synced_count']);
  final actual = <String, String>{};
  var note = '';
  final methods = rows(report['by_method']);
  final result = await formDialog<Json>(
    context,
    title: 'Smenani yopish #$id',
    width: 690,
    submitLabel: 'Smenani yopish',
    danger: true,
    content: (update, busy, _) => Column(
      children: [
        alert("Har bir to'lov usuli bo'yicha haqiqiy summani kiriting."),
        if (android && syncedCount > 0)
          info('Sinxronlangan oflayn savdolar', syncedCount),
        for (final method in methods)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: android
                ? _mobilePaymentReconciliation(method, actual, busy, update)
                : labeledControl(
                    '${method['payment_method']} · Kutilgan: ${money(method['expected'])}',
                    input(
                      label: 'Haqiqiy summa',
                      enabled: !busy,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      change: (v) =>
                          actual['${method['payment_method_id']}'] = v,
                    ),
                  ),
          ),
        const SizedBox(height: 10),
        input(label: 'Izoh', enabled: !busy, change: (v) => note = v),
      ],
    ),
    save: () {
      if (methods.any(
        (m) => _parseActual(actual['${m['payment_method_id']}']) == null,
      )) {
        throw const PosError(
          'Har bir to‘lov usuli uchun haqiqiy summani kiriting.',
        );
      }
      return session.api.closeShift(
        id,
        actual.map((key, value) => MapEntry(key, decimal(minor(value)))),
        note,
      );
    },
  );
  if (result != null) {
    if (context.mounted) await showReport(context, result);
    if (session.shiftId == id) session.shiftClosed();
  }
}

num? _parseActual(String? input) {
  final value = num.tryParse(
    (input ?? '').replaceAll(' ', '').replaceAll(',', '.'),
  );
  return value != null && value.isFinite ? value : null;
}

Widget _mobilePaymentReconciliation(
  Json method,
  Map<String, String> actual,
  bool busy,
  VoidCallback update,
) {
  final id = '${method['payment_method_id']}';
  final isCard = method['payment_method_type'] == 'card';
  final entered = _parseActual(actual[id]);
  final difference = entered == null
      ? null
      : minor(entered) - minor(method['expected']);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(),
      Text(
        '${method['payment_method']}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      info('Kutilgan summa', '${money(method['expected'])} so‘m'),
      input(
        label: isCard ? 'Haqiqiy terminal summasi' : 'Haqiqiy summa',
        enabled: !busy,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        change: (value) {
          actual[id] = value;
          update();
        },
      ),
      info(
        'Tafovut',
        difference == null ? null : '${money(decimal(difference))} so‘m',
        strong: true,
      ),
    ],
  );
}
