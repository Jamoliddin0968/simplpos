import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<bool?> showMobileCustomerEditor(
  BuildContext context,
  Cashier session, {
  Json? customer,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (_) => _CustomerEditor(session: session, customer: customer),
  ),
);

class _CustomerEditor extends StatefulWidget {
  const _CustomerEditor({required this.session, this.customer});

  final Cashier session;
  final Json? customer;

  @override
  State<_CustomerEditor> createState() => _CustomerEditorState();
}

class _CustomerEditorState extends State<_CustomerEditor> {
  static const fields = {
    'full_name': 'F.I.Sh.',
    'phone': 'Telefon',
    'extra_phone': 'Qo‘shimcha telefon',
    'address': 'Manzil',
    'telegram_chat_id': 'Telegram chat ID',
    'note': 'Izoh',
    'debt_limit': 'Qarz limiti',
    'default_debt_days': 'Nasiya muddati (kun)',
  };
  late final values = {
    for (final key in fields.keys) key: '${widget.customer?[key] ?? ''}',
  };
  late Object? price = widget.customer?['price_type'] ?? 0;
  late bool active = widget.customer?['is_active'] != false;
  late bool sms = widget.customer?['sms_enabled'] != false;
  late Future<List<Json>> prices = loadPrices();
  bool busy = false;
  bool uncertain = false;
  String? error;
  bool get canWrite => widget.session.can('customer.manage');
  bool get canSeePrices => widget.session.can('product.view');
  Future<List<Json>> loadPrices() => widget.session.api.list('price-types/');

  Future<void> save() async {
    if (busy || uncertain || !canWrite) return;
    final limit = values['debt_limit']!
        .trim()
        .replaceAll(' ', '')
        .replaceAll(',', '.');
    final parsed = num.tryParse(limit);
    final days = values['default_debt_days']!.trim();
    final parsedDays = int.tryParse(days);
    if (values['full_name']!.trim().isEmpty ||
        values['phone']!.trim().isEmpty ||
        (limit.isNotEmpty &&
            (parsed == null ||
                !parsed.isFinite ||
                parsed < 0 ||
                parsed > 999999999999.99)) ||
        (days.isNotEmpty && (parsedDays == null || parsedDays < 0))) {
      setState(
        () => error = 'Ism, telefon, qarz limiti va muddatni tekshiring.',
      );
      return;
    }
    final id = widget.customer?['id'];
    final body = <String, Object?>{
      for (final entry in values.entries)
        if (!{'debt_limit', 'default_debt_days'}.contains(entry.key))
          entry.key: entry.value.trim(),
      'debt_limit': parsed?.toStringAsFixed(2),
      'default_debt_days': parsedDays,
      if (canSeePrices) 'price_type': price == 0 ? null : price,
      'is_active': active,
      'sms_enabled': sms,
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (id == null) {
        await widget.session.api.post('customers/', body);
      } else {
        await widget.session.api.request('PATCH', 'customers/$id/', body: body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (problem) {
      if (mounted) {
        setState(() {
          uncertain =
              id == null &&
              (problem is! PosError ||
                  problem.status == null ||
                  problem.status! >= 500);
          error = uncertain
              ? 'Saqlash javobi kelmadi. Qayta yaratishdan oldin mijozlar ro‘yxatini tekshiring.'
              : '$problem';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disabled = !canWrite || busy || uncertain;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !busy,
          title: Text(
            widget.customer == null ? 'Yangi mijoz' : 'Mijozni tahrirlash',
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null) alert(error!, danger: true),
              for (final field in fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: input(
                    label: field.value,
                    initial: values[field.key],
                    enabled: !disabled,
                    keyboardType: switch (field.key) {
                      'phone' || 'extra_phone' => TextInputType.phone,
                      'debt_limit' => const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      'default_debt_days' => TextInputType.number,
                      _ => null,
                    },
                    change: (value) => values[field.key] = value,
                  ),
                ),
              if (canSeePrices)
                FutureBuilder<List<Json>>(
                  future: prices,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return OutlinedButton(
                        onPressed: disabled
                            ? null
                            : () => setState(() {
                                prices = loadPrices();
                              }),
                        child: const Text('Narx turlarini qayta yuklash'),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    return AbsorbPointer(
                      absorbing: disabled,
                      child: select(
                        [
                          {'id': 0, 'name': 'Standart'},
                          ...snapshot.data!,
                        ],
                        price,
                        (value) => price = value,
                        label: 'Narx turi',
                      ),
                    );
                  },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Faol'),
                value: active,
                onChanged: disabled
                    ? null
                    : (value) => setState(() => active = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('SMS eslatma'),
                value: sms,
                onChanged: disabled
                    ? null
                    : (value) => setState(() => sms = value),
              ),
            ],
          ),
        ),
        bottomNavigationBar: canWrite
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: disabled ? null : save,
                  child: const Text('Saqlash'),
                ),
              )
            : null,
      ),
    );
  }
}

Future<bool?> adjustMobileCustomerBalance(
  BuildContext context,
  Cashier session,
  int id,
) {
  var amount = '', note = '';
  var opening = false;
  var uncertain = false;
  return formDialog<bool>(
    context,
    title: 'Balansni tuzatish',
    content: (update, busy, _) => Column(
      children: [
        input(
          label: 'Summa (+ qarz oshadi, − kamayadi)',
          enabled: !busy && !uncertain,
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          change: (value) => amount = value,
        ),
        const SizedBox(height: 12),
        input(
          label: 'Izoh',
          enabled: !busy && !uncertain,
          change: (value) => note = value,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Boshlang‘ich qoldiq'),
          value: opening,
          onChanged: busy || uncertain
              ? null
              : (value) {
                  opening = value;
                  update();
                },
        ),
      ],
    ),
    save: () async {
      const check = PosError(
        'Javob kelmadi. Qayta yuborishdan oldin mijoz balansini tekshiring.',
      );
      if (uncertain) throw check;
      final value = num.tryParse(
        amount.trim().replaceAll(' ', '').replaceAll(',', '.'),
      );
      if (value == null ||
          !value.isFinite ||
          value.abs() > 999999999999.99 ||
          minor(value) == 0 ||
          note.trim().isEmpty) {
        throw const PosError('Noldan farqli summa va izohni kiriting.');
      }
      try {
        await session.api.post('customers/$id/adjust/', {
          'amount': decimal(minor(value)),
          'note': note.trim(),
          'opening': opening,
        });
      } catch (error) {
        uncertain =
            error is! PosError || error.status == null || error.status! >= 500;
        if (uncertain) throw check;
        rethrow;
      }
      return true;
    },
  );
}
