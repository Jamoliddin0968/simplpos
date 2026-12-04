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
    builder: (context) => AlertDialog(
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
}) async {
  final report = await session.api.shiftReport(session.shiftId);
  if (!context.mounted) return;
  if (!close) {
    await showReport(context, report);
    return;
  }
  final actual = <String, String>{};
  var note = '';
  final methods = rows(report['by_method']);
  final result = await formDialog<Json>(
    context,
    title: 'Smenani yopish #${session.shiftId}',
    width: 690,
    submitLabel: 'Smenani yopish',
    danger: true,
    content: (_, busy, _) => Column(
      children: [
        alert("Har bir to'lov usuli bo'yicha haqiqiy summani kiriting."),
        for (final method in methods)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(child: Text('${method['payment_method']}')),
                Expanded(child: Text('Kutilgan: ${money(method['expected'])}')),
                Expanded(
                  child: input(
                    hint: 'Haqiqiy summa',
                    enabled: !busy,
                    change: (v) => actual['${method['payment_method_id']}'] = v,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        input(label: 'Izoh', enabled: !busy, change: (v) => note = v),
      ],
    ),
    save: () {
      if (methods.any(
        (m) =>
            num.tryParse(
              (actual['${m['payment_method_id']}'] ?? '')
                  .replaceAll(' ', '')
                  .replaceAll(',', '.'),
            ) ==
            null,
      )) {
        throw const PosError(
          'Har bir to‘lov usuli uchun haqiqiy summani kiriting.',
        );
      }
      return session.api.closeShift(
        session.shiftId,
        actual.map((key, value) => MapEntry(key, decimal(minor(value)))),
        note,
      );
    },
  );
  if (result != null) {
    if (context.mounted) await showReport(context, result);
    session.shiftClosed();
  }
}
