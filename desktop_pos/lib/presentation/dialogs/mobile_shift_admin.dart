import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<void> openMobileAdminShift(BuildContext context, Cashier session) async {
  final registers = (await session.api.list('cash-registers/'))
      .where((row) => row['is_active'] == true && row['open_shift'] == null)
      .toList();
  if (!context.mounted) return;
  if (registers.isEmpty) {
    toast(context, 'Bo‘sh faol kassa yo‘q.');
    return;
  }
  var register = registers.first['id'] as int;
  var cash = '0';
  final opened = await formDialog<Json>(
    context,
    title: 'Smena ochish',
    submitLabel: 'Ochish',
    content: (_, busy, _) => Column(
      children: [
        AbsorbPointer(
          absorbing: busy,
          child: select(
            registers,
            register,
            (value) => register = value as int,
            label: 'Kassa',
          ),
        ),
        const SizedBox(height: 12),
        input(
          label: 'Boshlang‘ich naqd',
          initial: cash,
          enabled: !busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          change: (value) => cash = value,
        ),
      ],
    ),
    save: () async => session.api.openShift(register, _shiftCash(cash)),
  );
  final selected = session.register;
  if (opened != null && selected != null && selected['id'] == register) {
    await session.choose(selected);
  }
}

Future<void> takeMobileAdminShift(
  BuildContext context,
  Cashier session,
  Json shift,
) async {
  final canPick = session.can('product.view');
  final staff = canPick ? await session.api.list('users/cashiers/') : <Json>[];
  if (!context.mounted) return;
  final currentCashier = map(shift['active_cashier'])['id'];
  final options = [
    for (final row in staff)
      if (row['id'] != currentCashier)
        {'id': row['id'], 'name': row['full_name'] ?? row['username']},
  ];
  int? cashier;
  var cash = '';
  final updated = await formDialog<Json>(
    context,
    title: 'Kassirni almashtirish',
    submitLabel: 'Almashtirish',
    content: (_, busy, _) => Column(
      children: [
        if (canPick)
          AbsorbPointer(
            absorbing: busy,
            child: select(
              options,
              cashier,
              (value) => cashier = value as int?,
              label: 'Yangi kassir',
            ),
          )
        else
          input(
            label: 'Yangi kassir ID',
            enabled: !busy,
            keyboardType: TextInputType.number,
            change: (value) => cashier = int.tryParse(value.trim()),
          ),
        const SizedBox(height: 12),
        input(
          label: 'Topshirilgan naqd (ixtiyoriy)',
          enabled: !busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          change: (value) => cash = value,
        ),
      ],
    ),
    save: () async {
      if ((cashier ?? 0) <= 0 || cashier == currentCashier) {
        throw const PosError('Yangi kassirni tanlang.');
      }
      return session.api.takeShift(
        shift['id'] as int,
        cashier!,
        cash.trim().isEmpty ? null : _shiftCash(cash),
      );
    },
  );
  final selected = session.register;
  if (updated != null && selected != null && session.shiftId == shift['id']) {
    await session.choose(selected);
  }
}

String _shiftCash(String text) {
  final value = num.tryParse(
    text.trim().replaceAll(' ', '').replaceAll(',', '.'),
  );
  if (value == null ||
      !value.isFinite ||
      value < 0 ||
      value > 999999999999.99) {
    throw const PosError('Naqd summani tekshiring.');
  }
  return decimal(minor(value));
}
