import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/dialogs/receipts.dart';
import 'package:simplpos_cashier/presentation/dialogs/returns.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

class MobileSaleDetail extends StatefulWidget {
  const MobileSaleDetail({super.key, required this.session, required this.id});

  final Cashier session;
  final int id;

  @override
  State<MobileSaleDetail> createState() => _MobileSaleDetailState();
}

class _MobileSaleDetailState extends State<MobileSaleDetail> {
  late Future<Json> result = widget.session.api.sale(widget.id);
  bool busy = false;

  void reload() => setState(() {
    result = widget.session.api.sale(widget.id);
  });

  Future<void> operate(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) toast(context, error);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        reload();
      }
    }
  }

  Future<void> cancel(Json sale) async {
    var reason = '';
    var uncertain = false;
    await formDialog<bool>(
      context,
      title: 'Chekni bekor qilish',
      submitLabel: 'Bekor qilishni tasdiqlash',
      danger: true,
      content: (_, saving, _) => Column(
        children: [
          const Text(
            'Chekni bekor qilish uchun sotuv smenasi hali ochiq bo‘lishi kerak.',
          ),
          const SizedBox(height: 12),
          input(
            label: 'Sabab',
            lines: 2,
            enabled: !saving && !uncertain,
            change: (value) => reason = value,
          ),
        ],
      ),
      save: () async {
        const check = PosError('Javob kelmadi. Chek holatini tekshiring.');
        if (uncertain) throw check;
        if (reason.trim().isEmpty) throw const PosError('Sababni kiriting.');
        try {
          await widget.session.api.post('sales/${sale['id']}/cancel/', {
            'reason': reason.trim(),
          });
        } catch (error) {
          uncertain =
              error is! PosError ||
              error.status == null ||
              error.status! >= 500;
          if (uncertain) throw check;
          rethrow;
        }
        return true;
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Sotuv tafsilotlari'),
      actions: [
        IconButton(
          onPressed: busy ? null : reload,
          tooltip: 'Yangilash',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<Json>(
        future: result,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: OutlinedButton(
                onPressed: reload,
                child: const Text('Qayta urinish'),
              ),
            );
          }
          final sale = snapshot.data!;
          final items = rows(sale['items']);
          final showCost = widget.session.can('stock.view_cost');
          final canReturn =
              widget.session.can('sale.return') &&
              {'completed', 'partially_returned'}.contains(sale['status']) &&
              items.any(
                (line) =>
                    number(line['quantity']) >
                    number(line['returned_quantity']),
              );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${sale['number']}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              info('Holati', statusName(sale['status'])),
              info('Jami', '${money(sale['total_amount'])} so‘m', strong: true),
              info('Sana', timeText(sale['created_at'])),
              info('Kassa', sale['cash_register_name']),
              info('Kassir', sale['cashier_name']),
              if (sale['price_type_name'] != null)
                info('Narx turi', sale['price_type_name']),
              if (sale['customer_name'] != null)
                info('Mijoz', sale['customer_name']),
              if (number(sale['items_discount']) > 0)
                info(
                  'Tovar chegirmasi',
                  '${money(sale['items_discount'])} so‘m',
                ),
              if (number(sale['receipt_discount']) > 0)
                info(
                  'Chek chegirmasi',
                  '${money(sale['receipt_discount'])} so‘m',
                ),
              if (number(sale['vat_amount']) > 0)
                info('QQS', '${money(sale['vat_amount'])} so‘m'),
              if (sale['receipt_promotion_name'] != null)
                info('Aksiya', sale['receipt_promotion_name']),
              if (sale['discount_approved_by_name'] != null)
                info(
                  'Chegirmani tasdiqlagan',
                  sale['discount_approved_by_name'],
                ),
              if (number(sale['debt_remaining']) > 0)
                info('Qolgan qarz', '${money(sale['debt_remaining'])} so‘m'),
              if (sale['debt_due_date'] != null)
                info('Qarz muddati', sale['debt_due_date']),
              if ('${sale['note'] ?? ''}'.isNotEmpty)
                info('Izoh', sale['note']),
              if (sale['status'] == 'cancelled')
                alert(
                  'Bekor qilish sababi: ${sale['cancel_reason'] ?? '—'}',
                  danger: true,
                ),
              const Divider(),
              const ListTile(
                title: Text('Tovarlar'),
                contentPadding: EdgeInsets.zero,
              ),
              for (final item in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${item['product_name']}'),
                  subtitle: Text(
                    [
                      '${quantity(number(item['quantity']))} ${item['package_name']} × ${money(item['unit_price'])} so‘m',
                      if (number(item['returned_quantity']) > 0)
                        'Qaytarilgan: ${quantity(number(item['returned_quantity']))}',
                      if (showCost)
                        'Tannarx: ${money(item['cost_amount'])} so‘m',
                    ].join('\n'),
                  ),
                  trailing: Text('${money(item['net_total'])} so‘m'),
                ),
              const Divider(),
              const Text('To‘lovlar'),
              for (final payment in rows(sale['payments'])) ...[
                info(
                  '${payment['payment_method_name']}',
                  '${money(payment['amount'])} so‘m',
                ),
                if (number(payment['change_amount']) > 0)
                  info('Qaytim', '${money(payment['change_amount'])} so‘m'),
                if ('${payment['transaction_ref'] ?? ''}'.isNotEmpty)
                  info('Tranzaksiya raqami', payment['transaction_ref']),
              ],
              for (final returned in rows(sale['returns']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${returned['number']} · ${money(returned['total_amount'])} so‘m',
                  ),
                  subtitle: Text(timeText(returned['created_at'])),
                  onTap: widget.session.can('sale.return')
                      ? () => showMobileSaleReturnDetail(
                          context,
                          widget.session,
                          returned['id'],
                        )
                      : null,
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => operate(() async {
                        final store = map(
                          await widget.session.api.get('settings/'),
                        );
                        if (context.mounted) {
                          await showReceipt(context, store, sale);
                        }
                      }),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Chekni ko‘rish'),
              ),
              if (canReturn)
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => operate(
                          () => returnSale(context, widget.session, sale: sale),
                        ),
                  child: const Text('Qaytarish'),
                ),
              if (sale['status'] == 'completed' &&
                  widget.session.can('sale.cancel'))
                TextButton(
                  onPressed: busy ? null : () => operate(() => cancel(sale)),
                  child: const Text('Chekni bekor qilish'),
                ),
            ],
          );
        },
      ),
    ),
  );
}

Future<void> showMobileSaleReturnDetail(
  BuildContext context,
  Cashier session,
  Object? id,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _MobileSaleReturnDetail(session: session, id: id),
  ),
);

class _MobileSaleReturnDetail extends StatefulWidget {
  const _MobileSaleReturnDetail({required this.session, required this.id});
  final Cashier session;
  final Object? id;

  @override
  State<_MobileSaleReturnDetail> createState() =>
      _MobileSaleReturnDetailState();
}

class _MobileSaleReturnDetailState extends State<_MobileSaleReturnDetail> {
  late Future<Object?> result = load();

  Future<Object?> load() =>
      widget.session.api.get('sale-returns/${widget.id}/');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Qaytarish tafsilotlari')),
    body: SafeArea(
      child: FutureBuilder<Object?>(
        future: result,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: OutlinedButton(
                onPressed: () => setState(() {
                  result = load();
                }),
                child: const Text('Qayta urinish'),
              ),
            );
          }
          final returned = map(snapshot.data);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${returned['number']}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              info('Asl chek', returned['sale_number']),
              info('Sana', timeText(returned['created_at'])),
              info('Xodim', returned['user_name']),
              info(
                'Jami',
                '${money(returned['total_amount'])} so‘m',
                strong: true,
              ),
              info(
                'Qaytarilgan pul',
                '${money(returned['refund_amount'])} so‘m',
              ),
              info(
                'Qarz kamayishi',
                '${money(returned['debt_reduction_amount'])} so‘m',
              ),
              info('Usul', returned['refund_method_name']),
              info('Sabab', returned['reason']),
              for (final item in rows(returned['items']))
                info(
                  '${item['product_name']}',
                  '${quantity(number(item['quantity']))} · ${money(item['amount'])} so‘m',
                ),
            ],
          );
        },
      ),
    ),
  );
}
