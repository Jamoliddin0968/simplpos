import 'dart:math';

import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<void> returnSale(BuildContext context, Cashier session) async {
  final result = await showDialog<Json>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _Return(session),
  );
  if (result != null && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Qaytarish rasmiylashtirildi'),
        content: modalBody(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              info('Raqam', result['number']),
              info('Jami', money(result['total_amount']), strong: true),
              info('Pul qaytarildi', money(result['refund_amount'])),
              info('Qarz kamaydi', money(result['debt_reduction_amount'])),
            ],
          ),
        ),
        actions: [
          action('Yopish', () => Navigator.pop(context), primary: true),
        ],
      ),
    );
  }
}

class _Return extends StatefulWidget {
  const _Return(this.session);
  final Cashier session;
  @override
  State<_Return> createState() => _ReturnState();
}

class _ReturnState extends State<_Return> {
  Json? sale;
  String code = '', reason = '';
  Object? method;
  String? error;
  bool busy = false;
  final amounts = <int, num>{};
  final marks = <int, String>{};
  List<Json> get items => rows(sale?['items']);
  num _left(Json item) =>
      number(item['quantity']) - number(item['returned_quantity']);

  Future<void> run(Future<void> Function() cb) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await cb();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> find() => run(() async {
    final needle = code.trim().toUpperCase();
    if (needle.isEmpty) throw const PosError('Chek raqamini kiriting.');
    final found = await widget.session.api.findSale(needle);
    if (mounted) {
      setState(() {
        sale = found;
        amounts.clear();
        marks.clear();
      });
    }
  });

  Future<void> submit() => run(() async {
    if (sale == null || reason.trim().isEmpty) {
      throw const PosError('Sababni kiriting.');
    }
    final selected = <Json>[];
    for (final item in items) {
      final id = item['id'] as int;
      final qty = amounts[id] ?? 0;
      if (qty <= 0) continue;
      if (qty > _left(item)) {
        throw PosError('${item['product_name']}: miqdor qoldiqdan oshdi.');
      }
      selected.add({
        'sale_item_id': id,
        'quantity': quantity(qty),
        'marking_codes': (marks[id] ?? '')
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty)
            .toList(),
      });
    }
    final result = await widget.session.api.returnSale(
      sale!['id'],
      widget.session.shiftId,
      selected,
      method,
      reason.trim(),
    );
    if (mounted) {
      setState(() => busy = false);
      Navigator.pop(context, result);
    }
  });

  @override
  Widget build(BuildContext context) {
    final estimate = items.fold<num>(
      0,
      (sum, item) =>
          sum +
          number(item['net_total']) *
              (amounts[item['id']] ?? 0) /
              max(1e-9, number(item['quantity'])),
    );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text("Qaytarish (chek bo'yicha)"),
        content: modalBody(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: input(
                      hint: 'Chek raqami (masalan S-000012 yoki 12)',
                      autofocus: true,
                      enabled: !busy,
                      change: (v) => code = v,
                      submit: (_) => find(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  action('Topish', busy ? null : find, primary: true),
                ],
              ),
              if (error != null) alert(error!, danger: true),
              if (sale != null) ...[
                info(
                  '${sale!['number']} · ${sale!['cashier_name']}',
                  money(sale!['total_amount']),
                ),
                if (sale!['status'] != 'completed')
                  alert('Bu chek bekor qilingan', danger: true),
                for (final item in items)
                  Container(
                    key: ValueKey('${sale!['id']}:${item['id']}'),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      children: [
                        _returnLine(item),
                        if ((item['markings'] as List?)?.isNotEmpty == true)
                          input(
                            hint: 'Qaytariladigan markirovka kodlari',
                            lines: 2,
                            enabled: !busy,
                            change: (s) => marks[item['id'] as int] = s,
                          ),
                      ],
                    ),
                  ),
                select(
                  widget.session.methods,
                  method,
                  (v) => method = v,
                  label: 'Pul qaytarish usuli',
                ),
                const SizedBox(height: 10),
                input(
                  label: 'Sabab',
                  hint: 'Masalan: sifatsiz',
                  enabled: !busy,
                  change: (v) => reason = v,
                ),
                info('Taxminiy summa', money(estimate), strong: true),
              ],
            ],
          ),
          width: 730,
        ),
        actions: [
          action('Bekor', busy ? null : () => Navigator.pop(context)),
          action(
            'Qaytarishni rasmiylashtirish',
            !busy &&
                    sale?['status'] == 'completed' &&
                    amounts.values.any((n) => n > 0)
                ? submit
                : null,
            primary: true,
            danger: true,
          ),
        ],
      ),
    );
  }

  Widget _returnLine(Json item) => Row(
    children: [
      Expanded(
        child: Text('${item['product_name']} (${item['package_name']})'),
      ),
      Text('Qolgan: ${quantity(_left(item))}'),
      const SizedBox(width: 12),
      SizedBox(
        width: 110,
        child: input(
          initial: '0',
          label: 'Qaytariladi',
          enabled: !busy && _left(item) > 0,
          change: (v) => setState(() => amounts[item['id'] as int] = number(v)),
        ),
      ),
    ],
  );
}
