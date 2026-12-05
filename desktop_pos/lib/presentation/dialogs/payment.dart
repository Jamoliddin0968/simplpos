import 'dart:math';

import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/application/checkout.dart';

Future<Json?> takePayment(
  BuildContext context,
  Cashier session,
  Checkout cart,
) => showDialog<Json>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _Payment(session, cart),
);

class _Payment extends StatefulWidget {
  const _Payment(this.session, this.cart);
  final Cashier session;
  final Checkout cart;
  @override
  State<_Payment> createState() => _PaymentState();
}

class _PaymentState extends State<_Payment> {
  late final Json? cash;
  late final List<Json> others;
  final given = TextEditingController();
  final amounts = <int, TextEditingController>{};
  final refs = <int, TextEditingController>{};
  DateTime? due;
  bool busy = false;
  String? error;
  Checkout get cart => widget.cart;
  int get otherTotal => amounts.values.fold(0, (sum, c) => sum + minor(c.text));
  int get cashAmount => cash == null
      ? 0
      : max(0, min(minor(given.text), cart.total - otherTotal));
  int get change => cash == null ? 0 : max(0, minor(given.text) - cashAmount);
  int get debt => max(0, cart.total - otherTotal - cashAmount);

  String? get validation {
    if (minor(given.text) < 0 || amounts.values.any((c) => minor(c.text) < 0)) {
      return 'To‘lov summasi manfiy bo‘lmasligi kerak.';
    }
    if (otherTotal > cart.total) return 'To‘lov chek summasidan oshib ketdi.';
    if (debt > 0 && cart.customer == null) {
      return 'Nasiya uchun mijozni tanlang.';
    }
    if (debt > 0 && !widget.session.can('sale.debt')) {
      return 'Nasiya berishga ruxsatingiz yo‘q.';
    }
    for (final method in others) {
      if (method['requires_reference'] == true &&
          minor(amounts[method['id']]!.text) > 0 &&
          refs[method['id']]!.text.trim().isEmpty) {
        return '${method['name']} uchun tranzaksiya raqami kerak.';
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final methods = widget.session.methods;
    final cashMethods = methods.where((m) => m['type'] == 'cash');
    cash = cashMethods.isEmpty ? null : cashMethods.first;
    others = methods.where((m) => m['id'] != cash?['id']).toList();
    if (cash != null) given.text = decimal(cart.total);
    for (final m in others) {
      amounts[m['id'] as int] = TextEditingController();
      refs[m['id'] as int] = TextEditingController();
    }
    final days = number(cart.customer?['default_debt_days']).toInt();
    if (days > 0) due = DateTime.now().add(Duration(days: days));
  }

  @override
  void dispose() {
    given.dispose();
    for (final c in [...amounts.values, ...refs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void setOnly(int id) => setState(() {
    given.text = cash?['id'] == id ? decimal(cart.total) : '0';
    for (final entry in amounts.entries) {
      entry.value.text = entry.key == id ? decimal(cart.total) : '';
    }
  });

  Future<void> submit() async {
    if (busy || validation != null) return;
    setState(() {
      busy = true;
      error = null;
    });
    final payments = <Json>[
      for (final m in others)
        if (minor(amounts[m['id']]!.text) > 0)
          {
            'payment_method_id': m['id'],
            'amount': decimal(minor(amounts[m['id']]!.text)),
            'transaction_ref': refs[m['id']]!.text.trim(),
          },
      if (cash != null && cashAmount > 0)
        {
          'payment_method_id': cash!['id'],
          'amount': decimal(cashAmount),
          'received_amount': decimal(minor(given.text)),
        },
    ];
    try {
      final result = await cart.sell(
        payments,
        debt > 0 && due != null ? isoDate(due!) : null,
      );
      if (!mounted) return;
      setState(() => busy = false);
      Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget amountField(
      TextEditingController controller, {
      bool autofocus = false,
    }) => input(
      controller: controller,
      hint: '0',
      autofocus: autofocus,
      enabled: !busy,
      change: (_) => setState(() {}),
      submit: (_) => submit(),
    );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text("To'lov"),
        content: modalBody(
          Column(
            children: [
              Row(
                children: [
                  for (final metric in [
                    ("To'lanadi", cart.total),
                    ('Qaytim', change),
                    ('Nasiya', debt),
                  ])
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(metric.$1),
                          Text(
                            money(decimal(metric.$2)),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (cash != null)
                    action(
                      'Hammasi naqd',
                      busy ? null : () => setOnly(cash!['id'] as int),
                    ),
                  for (final m in others)
                    action(
                      'Hammasi ${m['name']}',
                      busy ? null : () => setOnly(m['id'] as int),
                    ),
                ],
              ),
              const Divider(height: 24),
              if (cash != null)
                _line(
                  '${cash!['name']} (berilgan pul)',
                  amountField(given, autofocus: true),
                ),
              for (final m in others)
                _line(
                  '${m['name']}',
                  Row(
                    children: [
                      Expanded(child: amountField(amounts[m['id']]!)),
                      if (m['requires_reference'] == true) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: input(
                            controller: refs[m['id']]!,
                            hint: 'Tranzaksiya raqami',
                            enabled: !busy,
                            change: (_) => setState(() {}),
                            submit: (_) => submit(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (debt > 0 && cart.customer != null) ...[
                _line(
                  'Nasiya muddati',
                  action(
                    due == null ? 'Sanani tanlang' : isoDate(due!),
                    busy
                        ? null
                        : () async {
                            final today = DateUtils.dateOnly(DateTime.now());
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: due ?? today,
                              firstDate: today,
                              lastDate: DateTime(today.year + 20),
                            );
                            if (mounted && picked != null) {
                              setState(() => due = picked);
                            }
                          },
                    icon: Icons.calendar_today_outlined,
                  ),
                ),
                info(
                  '${cart.customer!['full_name']} · joriy qarz',
                  money(cart.customer!['debt_balance']),
                ),
              ],
              if (error != null || validation != null)
                alert(error ?? validation!, danger: error != null),
            ],
          ),
          width: 580,
        ),
        actions: [
          action('Bekor (Esc)', busy ? null : () => Navigator.pop(context)),
          action(
            debt > 0 ? 'Nasiya bilan yakunlash' : 'Yakunlash',
            busy || validation != null ? null : submit,
            primary: true,
            keyHint: 'Enter',
          ),
        ],
      ),
    );
  }

  Widget _line(String label, Widget control) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Row(
      children: [
        Expanded(flex: 2, child: Text(label)),
        const SizedBox(width: 8),
        Expanded(flex: 4, child: control),
      ],
    ),
  );
}
