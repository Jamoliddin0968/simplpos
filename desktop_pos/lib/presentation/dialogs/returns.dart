import 'dart:math';

import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

Future<void> returnSale(
  BuildContext context,
  Cashier session, {
  Json? sale,
}) async {
  final methods = sale == null
      ? session.methods
      : (await session.api.list(
          'payment-methods/',
        )).where((row) => row['is_active'] == true).toList();
  final shifts = sale != null && session.can('report.cashier')
      ? await session.api.list('shifts/', {'status': 'open'})
      : <Json>[];
  if (!context.mounted) return;
  final result = await showDialog<Json>(
    context: context,
    barrierDismissible: false,
    builder: (context) =>
        _Return(session, sale: sale, methods: methods, shifts: shifts),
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
  const _Return(
    this.session, {
    this.sale,
    required this.methods,
    required this.shifts,
  });
  final Cashier session;
  final Json? sale;
  final List<Json> methods, shifts;
  @override
  State<_Return> createState() => _ReturnState();
}

class _ReturnState extends State<_Return> {
  late Json? sale = widget.sale;
  late int shiftId = widget.session.active ? widget.session.shiftId : 0;
  String code = '', reason = '';
  Object? method;
  String? error;
  bool busy = false;
  bool uncertain = false;
  final amounts = <int, num>{};
  final marks = <int, String>{};
  List<Json> get items => rows(sale?['items']);
  bool get returnable =>
      {'completed', 'partially_returned'}.contains(sale?['status']);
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
    if (shiftId <= 0) throw const PosError('Ochiq smenani tanlang.');
    Json result;
    try {
      result = await widget.session.api.returnSale(
        sale!['id'],
        shiftId,
        selected,
        method,
        reason.trim(),
      );
    } catch (error) {
      if (error is PosError && error.status != null && error.status! < 500) {
        rethrow;
      }
      uncertain = true;
      throw const PosError(
        'Qaytarish javobi kelmadi. Qayta yuborishdan oldin chekni tekshiring.',
      );
    }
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
      child: WorkDialog(
        title: const Text("Qaytarish (chek bo'yicha)"),
        content: modalBody(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.sale == null && !uncertain)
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
                if (!returnable)
                  alert('Bu chekni qaytarib bo‘lmaydi.', danger: true),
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
                if (widget.sale != null) ...[
                  if (widget.session.can('report.cashier'))
                    select(
                      [
                        for (final row in widget.shifts)
                          {
                            'id': row['id'],
                            'name':
                                '#${row['id']} · ${row['cash_register_name'] ?? ''}',
                          },
                      ],
                      shiftId,
                      (value) => shiftId = value as int? ?? 0,
                      label: 'Ochiq smena',
                    )
                  else
                    input(
                      initial: shiftId > 0 ? '$shiftId' : '',
                      label: 'Ochiq smena ID',
                      keyboardType: TextInputType.number,
                      enabled: !busy,
                      change: (value) =>
                          shiftId = int.tryParse(value.trim()) ?? 0,
                    ),
                  const SizedBox(height: 10),
                ],
                select(
                  widget.methods,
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
                    !uncertain &&
                    returnable &&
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

  Widget _returnLine(Json item) => labeledControl(
    '${item['product_name']} (${item['package_name']}) · Qolgan: ${quantity(_left(item))}',
    input(
      initial: '0',
      label: 'Qaytariladi',
      enabled: !busy && _left(item) > 0,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      change: (v) => setState(() => amounts[item['id'] as int] = number(v)),
    ),
  );
}
