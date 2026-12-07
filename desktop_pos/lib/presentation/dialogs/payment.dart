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
) => defaultTargetPlatform == TargetPlatform.android
    ? Navigator.of(
        context,
      ).push<Json>(MaterialPageRoute(builder: (_) => _Payment(session, cart)))
    : showDialog<Json>(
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
  TextEditingController? activeAmount;
  DateTime? due;
  bool busy = false;
  bool terminalConfirmed = false;
  bool missingPaymentMethod = false;
  String mobileMode = 'choose';
  int? mobileMethod;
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
      mobileMode = 'other';
      final restored = rows(saved['payments']);
      if (restored.length == 1 && !missingPaymentMethod) {
        final id = restored.single['payment_method_id'];
        if (id == cash?['id']) {
          mobileMode = 'cash';
        } else if (others.any(
          (method) => method['id'] == id && method['type'] == 'card',
        )) {
          mobileMode = 'terminal';
          mobileMethod = id as int;
        }
      }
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
    activeAmount = cash?['id'] == id ? given : amounts[id];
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
    }) => Focus(
      onFocusChange: (focused) {
        if (focused) activeAmount = controller;
      },
      child: input(
        controller: controller,
        hint: '0',
        autofocus: autofocus && !android,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        enabled: !busy && !editingLocked,
        change: (_) => setState(() => terminalConfirmed = false),
        submit: (_) => submit(),
      ),
    );
    if (android) return _mobilePayment(amountField);
    final size = MediaQuery.sizeOf(context);
    if (size.width >= 1140 && size.height >= 650) {
      return _desktopPayment(amountField);
    }
    return PopScope(
      canPop: !busy,
      child: WorkDialog(
        title: const Text("To'lov"),
        alignment: MediaQuery.sizeOf(context).width >= 1140
            ? Alignment.centerRight
            : null,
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

  Widget _desktopPayment(
    Widget Function(TextEditingController, {bool autofocus}) amountField,
  ) {
    final colors = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final width = min(1124.0, size.width - 224);
    final summaryWidth = width * .42;
    final compact = size.height < 800;
    final methods = [?cash, ...others];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        alignment: Alignment.centerRight,
        insetPadding: const EdgeInsets.only(left: 24, top: 24, bottom: 24),
        contentPadding: EdgeInsets.zero,
        backgroundColor: colors.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(left: Radius.circular(16)),
        ),
        content: SizedBox(
          width: width,
          height: size.height - 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: summaryWidth,
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text("To'lov", style: TextStyle(fontSize: 26)),
                      const SizedBox(height: 8),
                      Text('${cart.customer?['full_name'] ?? 'Joriy chek'}'),
                      const SizedBox(height: 24),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final (index, line) in cart.lines.indexed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 13,
                                        backgroundColor: colors.primary,
                                        foregroundColor: colors.onPrimary,
                                        child: Text(
                                          '${index + 1}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(line.name)),
                                      const SizedBox(width: 8),
                                      Text('× ${quantity(line.count)}'),
                                    ],
                                  ),
                                ),
                              ),
                            const SizedBox(height: 24),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                children: [
                                  info(
                                    "To'lanadi",
                                    '${money(decimal(cart.total))} so‘m',
                                    strong: true,
                                  ),
                                  const SizedBox(height: 12),
                                  info(
                                    'Qaytim',
                                    '${money(decimal(change))} so‘m',
                                  ),
                                  if (debt > 0)
                                    info(
                                      'Nasiya',
                                      '${money(decimal(debt))} so‘m',
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                            const Text('To‘lov usuli'),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final method in methods)
                                  SizedBox(
                                    width: (summaryWidth - 64 - 8) / 2,
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 20,
                                        ),
                                        backgroundColor:
                                            (method['id'] == cash?['id']
                                                    ? cashAmount
                                                    : minor(
                                                        amounts[method['id']]!
                                                            .text,
                                                      )) >
                                                0
                                            ? colors.primary
                                            : null,
                                        foregroundColor:
                                            (method['id'] == cash?['id']
                                                    ? cashAmount
                                                    : minor(
                                                        amounts[method['id']]!
                                                            .text,
                                                      )) >
                                                0
                                            ? colors.onPrimary
                                            : colors.primary,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      onPressed: busy
                                          ? null
                                          : () => setOnly(method['id'] as int),
                                      icon: Icon(
                                        method['type'] == 'cash'
                                            ? Icons.payments_outlined
                                            : Icons.credit_card_outlined,
                                      ),
                                      label: Text(
                                        method['id'] == cash?['id']
                                            ? 'Hammasi naqd'
                                            : "Hammasi ${method['name']}",
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      action(
                        debt > 0 ? 'Nasiya bilan yakunlash' : 'Yakunlash',
                        busy || validation != null ? null : submit,
                        primary: true,
                        height: 52,
                        keyHint: 'Enter',
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Text('Bekor (Esc)'),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: colors.surface,
                  child: Padding(
                    padding: EdgeInsets.all(compact ? 20 : 32),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: compact ? 12 : 24),
                          const Text(
                            'To‘lov summasi',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 24),
                          ),
                          SizedBox(height: compact ? 12 : 20),
                          Text(
                            '${money(decimal(cart.total))} so‘m',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 36,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: compact ? 16 : 28),
                          if (cash != null)
                            _line(
                              '${cash!['name']} (berilgan pul)',
                              amountField(given, autofocus: true),
                            ),
                          for (final method in others)
                            _line(
                              '${method['name']}',
                              _methodFields(
                                method,
                                amountField(amounts[method['id']]!),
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
                                        final today = DateUtils.dateOnly(
                                          DateTime.now(),
                                        );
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
                          SizedBox(height: compact ? 12 : 24),
                          Center(
                            child: SizedBox(
                              width: 354,
                              child: GridView.count(
                                crossAxisCount: 3,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                mainAxisSpacing: compact ? 10 : 16,
                                crossAxisSpacing: 16,
                                mainAxisExtent: compact ? 58 : 86,
                                children: [
                                  for (final digit in [
                                    '1',
                                    '2',
                                    '3',
                                    '4',
                                    '5',
                                    '6',
                                    '7',
                                    '8',
                                    '9',
                                    '.',
                                    '0',
                                    '⌫',
                                  ])
                                    FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => _enterAmount(digit),
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            colors.surfaceContainerHigh,
                                        foregroundColor: colors.onSurface,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        digit,
                                        style: const TextStyle(fontSize: 26),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _enterAmount(String digit) {
    if (cash == null && amounts.isEmpty) {
      return;
    }
    final controller =
        activeAmount ?? (cash == null ? amounts.values.first : given);
    final value = controller.text;
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : value.length;
    final end = selection.isValid ? selection.end : value.length;
    final removeStart = digit == '⌫' && start == end
        ? max(0, start - 1)
        : start;
    final replacement = digit == '⌫' ? '' : digit;
    final updated = value.replaceRange(removeStart, end, replacement);
    if (updated.isNotEmpty && !RegExp(r'^\d*\.?\d{0,2}$').hasMatch(updated)) {
      return;
    }
    setState(() {
      terminalConfirmed = false;
      controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(
          offset: removeStart + replacement.length,
        ),
      );
    });
  }

  void _chooseMobile(String mode, [Json? method]) {
    if (busy || editingLocked) return;
    if (method != null) {
      setOnly(method['id'] as int);
    } else if (mode == 'other') {
      setState(() {
        given.text = '0';
        for (final controller in amounts.values) {
          controller.clear();
        }
      });
    }
    setState(() {
      mobileMode = mode;
      mobileMethod = method?['id'] as int?;
    });
  }

  Widget _mobilePayment(
    Widget Function(TextEditingController, {bool autofocus}) amountField,
  ) {
    final choosing = mobileMode == 'choose';
    final cards = others.where((method) => method['type'] == 'card');
    final visibleMethods = mobileMode == 'terminal'
        ? others.where((method) => method['id'] == mobileMethod)
        : others;
    final canSubmit =
        !choosing &&
        !busy &&
        validation == null &&
        (terminalTotal == 0 || terminalConfirmed);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (mobileMode) {
            'cash' => 'Naqd to‘lov',
            'terminal' => 'Bank terminali',
            'other' => 'Boshqa to‘lov',
            _ => 'To‘lov',
          }),
          leading: IconButton(
            tooltip: 'Orqaga',
            onPressed: busy
                ? null
                : () {
                    if (!choosing && !editingLocked) {
                      setState(() => mobileMode = 'choose');
                    } else {
                      Navigator.pop(context);
                    }
                  },
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${money(decimal(cart.total))} so‘m',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 20),
              if (choosing) ...[
                if (cash != null)
                  _paymentChoice(
                    'Naqd',
                    Icons.payments_outlined,
                    () => _chooseMobile('cash', cash),
                  ),
                for (final method in cards)
                  _paymentChoice(
                    'Bank terminali · ${method['name']}',
                    Icons.credit_card,
                    () => _chooseMobile('terminal', method),
                  ),
                _paymentChoice(
                  'Boshqa to‘lov va nasiya',
                  Icons.more_horiz,
                  () => _chooseMobile('other'),
                ),
              ] else ...[
                if (retrying)
                  alert(
                    'Oldingi sotuv javobi kelmadi. Terminaldan qayta to‘lov olmang. Sotuvni shu ma’lumotlar bilan yuboring.',
                  ),
                if (!editingLocked)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() => mobileMode = 'choose'),
                    child: const Text('To‘lov usulini o‘zgartirish'),
                  ),
                if (mobileMode == 'cash') ...[
                  _line('Olingan pul', amountField(given)),
                  if (!editingLocked)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final value in {
                          cart.total,
                          50000,
                          100000,
                        }.where((value) => value >= cart.total))
                          action(
                            money(decimal(value)),
                            busy
                                ? null
                                : () => setState(
                                    () => given.text = decimal(value),
                                  ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  info(
                    'Qaytim',
                    '${money(decimal(change))} so‘m',
                    strong: true,
                  ),
                ] else ...[
                  if (mobileMode == 'other' && cash != null)
                    _line(
                      '${cash!['name']} (berilgan pul)',
                      amountField(given),
                    ),
                  for (final method in visibleMethods)
                    _line(
                      '${method['name']}',
                      _methodFields(
                        method,
                        amountField(amounts[method['id']]!),
                      ),
                    ),
                ],
                if (terminalTotal > 0 && !terminalHeld && !retrying)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: FilledButton.icon(
                      onPressed: busy || validation != null
                          ? null
                          : () => holdTerminal(),
                      icon: const Icon(Icons.credit_card),
                      label: const Text('Terminal to‘lovini boshlash'),
                    ),
                  ),
                if (terminalHeld && !retrying)
                  alert(
                    'Avval terminaldagi to‘lov holatini tekshiring. Tasdiqlangan to‘lovni takrorlamang.',
                  ),
                if (terminalTotal > 0 && (terminalHeld || retrying))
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
                if (debt > 0) ...[
                  const SizedBox(height: 12),
                  info('Nasiya', '${money(decimal(debt))} so‘m', strong: true),
                  if (cart.customer != null) ...[
                    Text('${cart.customer!['full_name']}'),
                    _line(
                      'Nasiya muddati',
                      action(
                        due == null ? 'Sanani tanlang' : isoDate(due!),
                        busy || editingLocked
                            ? null
                            : () async {
                                final today = DateUtils.dateOnly(
                                  DateTime.now(),
                                );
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
                  ],
                ],
                if (error != null || validation != null)
                  alert(error ?? validation!, danger: true),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: const Text('Bekor'),
                ),
                if (!choosing) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: canSubmit ? submit : null,
                      child: Text(
                        busy
                            ? 'Saqlanmoqda…'
                            : debt > 0
                            ? 'Nasiya bilan yakunlash'
                            : 'Yakunlash',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _paymentChoice(String title, IconData icon, VoidCallback choose) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(60),
            alignment: Alignment.centerLeft,
          ),
          onPressed: busy ? null : choose,
          icon: Icon(icon),
          label: Text(title),
        ),
      );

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
