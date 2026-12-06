import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';

Future<bool?> cashMovement(BuildContext context, Cashier session) {
  var direction = 'out', amount = '', reason = '';
  return formDialog<bool>(
    context,
    title: 'Kassa kirim / chiqim',
    content: (update, busy, _) => Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            action(
              "Kassaga pul qo'yish",
              busy
                  ? null
                  : () {
                      direction = 'in';
                      update();
                    },
              primary: direction == 'in',
            ),
            action(
              'Kassadan pul olish',
              busy
                  ? null
                  : () {
                      direction = 'out';
                      update();
                    },
              primary: direction == 'out',
            ),
          ],
        ),
        const SizedBox(height: 12),
        input(
          label: 'Summa',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          enabled: !busy,
          autofocus: true,
          change: (s) => amount = s,
        ),
        const SizedBox(height: 10),
        input(
          label: 'Sabab',
          hint: 'Inkassatsiya, maydalash, boshqa',
          enabled: !busy,
          change: (s) => reason = s,
        ),
      ],
    ),
    save: () async {
      if (minor(amount) <= 0 || reason.trim().isEmpty) {
        throw const PosError('Musbat summa va sababni kiriting.');
      }
      await session.api.cashOperation(
        session.shiftId,
        direction,
        minor(amount),
        reason.trim(),
      );
      return true;
    },
  );
}

Future<bool?> receiveDebt(BuildContext context, Cashier session) async {
  final customer = await findCustomer(
    context,
    session,
    create: false,
    debtors: true,
  );
  if (!context.mounted || customer == null) return null;
  Object? method;
  var amount = '', note = '';
  return formDialog<bool>(
    context,
    title: "Mijozdan qarz to'lovi",
    submitLabel: 'Qabul qilish',
    content: (_, busy, _) => Column(
      children: [
        info(
          '${customer['full_name']} · Joriy qarz',
          money(customer['debt_balance']),
        ),
        select(
          session.methods,
          method,
          (v) => method = v,
          label: "To'lov usuli",
        ),
        const SizedBox(height: 12),
        input(
          label: 'Summa',
          enabled: !busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          change: (s) => amount = s,
        ),
        const SizedBox(height: 12),
        input(label: 'Izoh', enabled: !busy, change: (s) => note = s),
      ],
    ),
    save: () async {
      if (method == null || minor(amount) <= 0) {
        throw const PosError('To‘lov usuli va musbat summani kiriting.');
      }
      await session.api.receiveDebt(
        customer['id'],
        session.shiftId,
        method!,
        minor(amount),
        note,
      );
      return true;
    },
  );
}
