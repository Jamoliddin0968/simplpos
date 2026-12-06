import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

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
  bool terminalConfirmed = false;
  bool missingPaymentMethod = false;
  bool get retrying => android && cart.salePending;
  bool get terminalHeld => android && cart.terminalPayment.isNotEmpty;
  bool get editingLocked => retrying || terminalHeld;
  bool get android => defaultTargetPlatform == TargetPlatform.android;
  int get terminalTotal => others
      .where((method) => method['type'] == 'card')
      .fold(0, (sum, method) => sum + minor(amounts[method['id']]!.text));
  String? error;
  Checkout get cart => widget.cart;
  int get otherTotal => amounts.values.fold(0, (sum, c) => sum + minor(c.text));
  int get cashAmount => cash == null
      ? 0
      : max(0, min(minor(given.text), cart.total - otherTotal));
  int get change => cash == null ? 0 : max(0, minor(given.text) - cashAmount);
  int get debt => max(0, cart.total - otherTotal - cashAmount);

  String? get validation {
    if (missingPaymentMethod) {
      return 'Saqlangan to‘lov usuli hozir faol emas. Menejer bilan tekshiring.';
    }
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
      if ((!android || terminalHeld || retrying) &&
          method['requires_reference'] == true &&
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
    if (android && cart.pendingPayment.isNotEmpty) {
      final saved = cart.pendingPayment;
      given.text = '0';
      for (final payment in rows(saved['payments'])) {
        final id = payment['payment_method_id'];
        if (cash?['id'] == id) {
          given.text = '${payment['received_amount'] ?? payment['amount']}';
        } else {
          if (!amounts.containsKey(id)) missingPaymentMethod = true;
          amounts[id]?.text = '${payment['amount']}';
          refs[id]?.text = '${payment['transaction_ref'] ?? ''}';
        }
      }
      due = DateTime.tryParse('${saved['due'] ?? ''}');
      terminalConfirmed = retrying || saved['confirmed'] == true;
    }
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
    terminalConfirmed = false;
    given.text = cash?['id'] == id ? decimal(cart.total) : '0';
    for (final entry in amounts.entries) {
      entry.value.text = entry.key == id ? decimal(cart.total) : '';
    }
  });

  List<Json> get payments => <Json>[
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

  String? get dueDate => debt > 0 && due != null ? isoDate(due!) : null;

  Future<void> holdTerminal({bool confirmed = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await cart.holdTerminal(payments, dueDate, confirmed: confirmed);
      if (mounted) setState(() => terminalConfirmed = confirmed);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> cancelTerminal() async {
    if (!await confirm(
          context,
          'Terminalda pul yechilmagan yoki qaytarilganini tekshirdingizmi?',
          'Tekshirdim',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      await cart.cancelTerminal();
      if (mounted) {
        setState(() {
          terminalConfirmed = false;
          missingPaymentMethod = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy ||
        validation != null ||
        android && terminalTotal > 0 && !terminalConfirmed) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await cart.sell(payments, dueDate);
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
      autofocus: autofocus && !android,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      enabled: !busy && !editingLocked,
      change: (_) => setState(() => terminalConfirmed = false),
      submit: (_) => submit(),
    );
    return PopScope(
      canPop: !busy,
      child: WorkDialog(
        title: const Text("To'lov"),
        content: modalBody(
          Column(
            children: [
              if (android) ...[
                info(
                  "To'lanadi",
                  '${money(decimal(cart.total))} so‘m',
                  strong: true,
                ),
                info('Qaytim', '${money(decimal(change))} so‘m'),
                if (debt > 0) info('Nasiya', '${money(decimal(debt))} so‘m'),
              ] else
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
              if (retrying)
                alert(
                  'Oldingi sotuv javobi kelmadi. Terminaldan qayta to‘lov olmang. Sotuvni shu ma’lumotlar bilan yuboring.',
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (cash != null)
                    action(
                      'Hammasi naqd',
                      busy || editingLocked
                          ? null
                          : () => setOnly(cash!['id'] as int),
                    ),
                  for (final m in others)
                    action(
                      'Hammasi ${m['name']}',
                      busy || editingLocked
                          ? null
                          : () => setOnly(m['id'] as int),
                    ),
                ],
              ),
              if (android && terminalTotal > 0 && !terminalHeld && !retrying)
                action(
                  'Terminal to‘lovini boshlash',
                  busy || validation != null ? null : () => holdTerminal(),
                  primary: true,
                ),
              if (terminalHeld && !retrying)
                alert(
                  'Avval terminaldagi to‘lov holatini tekshiring. Tasdiqlangan to‘lovni takrorlamang.',
                ),
              if (android && terminalTotal > 0 && (terminalHeld || retrying))
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: terminalConfirmed,
                  onChanged: busy || retrying
                      ? null
                      : (value) => holdTerminal(confirmed: value ?? false),
                  title: Text(
                    'Terminalda ${money(decimal(terminalTotal))} so‘m to‘landi',
                  ),
                  subtitle: const Text(
                    'Bank terminali tasdiqlagandan keyin belgilang.',
                  ),
                ),
              if (terminalHeld && !retrying)
                action(
                  'Terminal to‘lovini bekor qilish',
                  busy ? null : cancelTerminal,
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
                  _methodFields(m, amountField(amounts[m['id']]!)),
                ),
              if (debt > 0 && cart.customer != null) ...[
                _line(
                  'Nasiya muddati',
                  action(
                    due == null ? 'Sanani tanlang' : isoDate(due!),
                    busy || editingLocked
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
          action(
            android ? 'Bekor' : 'Bekor (Esc)',
            busy ? null : () => Navigator.pop(context),
          ),
          action(
            debt > 0 ? 'Nasiya bilan yakunlash' : 'Yakunlash',
            busy ||
                    validation != null ||
                    android && terminalTotal > 0 && !terminalConfirmed
                ? null
                : submit,
            primary: true,
            keyHint: android ? null : 'Enter',
          ),
        ],
      ),
    );
  }

  Widget _methodFields(Json method, Widget amount) {
    if (method['requires_reference'] != true) return amount;
    final reference = input(
      controller: refs[method['id']]!,
      hint: 'Tranzaksiya raqami',
      enabled: !busy && !retrying && !terminalConfirmed,
      change: (_) => setState(() {}),
      submit: (_) => submit(),
    );
    if (android) {
      return Column(children: [amount, const SizedBox(height: 8), reference]);
    }
    return Row(
      children: [
        Expanded(child: amount),
        const SizedBox(width: 8),
        Expanded(child: reference),
      ],
    );
  }

  Widget _line(String label, Widget control) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: labeledControl(label, control),
  );
}
