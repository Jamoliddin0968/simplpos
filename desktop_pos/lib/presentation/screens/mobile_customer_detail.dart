import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'mobile_customer_editor.dart';
import 'mobile_customer_sales.dart';
import 'mobile_supplier.dart';

Future<void> showMobileCustomerDetail(
  BuildContext context,
  Cashier session,
  Json customer,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileCustomerDetail(session: session, customer: customer),
  ),
);

class MobileCustomerDetail extends StatefulWidget {
  const MobileCustomerDetail({
    super.key,
    required this.session,
    required this.customer,
  });

  final Cashier session;
  final Json customer;

  @override
  State<MobileCustomerDetail> createState() => _MobileCustomerDetailState();
}

class _MobileCustomerDetailState extends State<MobileCustomerDetail> {
  late Future<List<Object?>> details = load();
  int get id => widget.customer['id'] as int;
  bool get canPay => widget.session.can('customer.payment');

  Future<List<Object?>> load() => Future.wait([
    widget.session.api.get('customers/$id/'),
    widget.session.api.get('customers/$id/debts/'),
    if (canPay) widget.session.api.list('customer-payments/', {'customer': id}),
  ]);

  void reload() => setState(() {
    details = load();
  });

  Future<void> pay(Json customer) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            _CustomerPayment(session: widget.session, customer: customer),
      ),
    );
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Mijoz kartasi'),
      actions: [
        IconButton(
          onPressed: reload,
          icon: const Icon(Icons.refresh),
          tooltip: 'Yangilash',
        ),
      ],
    ),
    body: FutureBuilder<List<Object?>>(
      future: details,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${snapshot.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: reload,
                    child: const Text('Qayta urinish'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final values = snapshot.data!;
        final customer = map(values[0]);
        final debts = rows(values[1]);
        final payments = canPay ? rows(values[2]) : <Json>[];
        final canManage = widget.session.can('customer.manage');
        return DefaultTabController(
          length: canPay ? 2 : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${customer['full_name']}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (canManage || widget.session.can('sale.create'))
                          PopupMenuButton<String>(
                            tooltip: 'Mijoz amallari',
                            itemBuilder: (_) => [
                              if (widget.session.can('sale.create'))
                                const PopupMenuItem(
                                  value: 'sales',
                                  child: Text('Xaridlar tarixi'),
                                ),
                              if (canManage) ...const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Tahrirlash'),
                                ),
                                PopupMenuItem(
                                  value: 'adjust',
                                  child: Text('Balansni tuzatish'),
                                ),
                                PopupMenuItem(
                                  value: 'statement',
                                  child: Text('Hisob-kitob tarixi'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Mijozni o‘chirish'),
                                ),
                              ],
                            ],
                            onSelected: (value) async {
                              if (value == 'sales') {
                                await showMobileCustomerSales(
                                  context,
                                  widget.session,
                                  id,
                                  customerName: '${customer['full_name']}',
                                );
                              } else if (value == 'edit') {
                                await showMobileCustomerEditor(
                                  context,
                                  widget.session,
                                  customer: customer,
                                );
                              } else if (value == 'adjust') {
                                await adjustMobileCustomerBalance(
                                  context,
                                  widget.session,
                                  id,
                                );
                              } else if (value == 'delete') {
                                final accepted = await confirm(
                                  context,
                                  'Mijozni o‘chirasizmi?',
                                  'O‘chirish',
                                );
                                if (!accepted || !context.mounted) return;
                                try {
                                  await widget.session.api.request(
                                    'DELETE',
                                    'customers/$id/',
                                  );
                                  if (context.mounted) Navigator.pop(context);
                                } catch (error) {
                                  if (context.mounted) toast(context, error);
                                }
                                return;
                              } else {
                                await showMobileAccountStatement(
                                  context,
                                  widget.session,
                                  'customers/$id/statement/',
                                );
                              }
                              if (mounted) reload();
                            },
                          ),
                      ],
                    ),
                    if ('${customer['phone'] ?? ''}'.isNotEmpty)
                      SelectableText('${customer['phone']}'),
                    if ('${customer['address'] ?? ''}'.isNotEmpty)
                      Text('${customer['address']}'),
                    info(
                      'Qarz',
                      '${money(customer['debt_balance'])} so‘m',
                      strong: true,
                    ),
                    info(
                      'Muddati o‘tgan',
                      '${money(customer['overdue_amount'])} so‘m',
                    ),
                    if (canPay)
                      FilledButton.icon(
                        onPressed: () => pay(customer),
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Qarz to‘lovi'),
                      ),
                  ],
                ),
              ),
              TabBar(
                tabs: [
                  const Tab(text: 'Ochiq qarzlar'),
                  if (canPay) const Tab(text: 'To‘lovlar tarixi'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    debts.isEmpty
                        ? const Center(
                            child: Text('Ochiq nasiya cheklari yo‘q'),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: debts.length,
                            itemBuilder: (context, index) {
                              final debt = debts[index];
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        '${debt['number']}',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      Text(timeText(debt['created_at'])),
                                      info(
                                        'Qolgan qarz',
                                        '${money(debt['debt_remaining'])} so‘m',
                                        strong: true,
                                      ),
                                      info(
                                        'To‘langan',
                                        '${money(debt['debt_paid_amount'])} so‘m',
                                      ),
                                      info(
                                        'To‘lov muddati',
                                        debt['debt_due_date'],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                    if (canPay)
                      payments.isEmpty
                          ? const Center(child: Text('To‘lovlar yo‘q'))
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: payments.length,
                              itemBuilder: (context, index) {
                                final payment = payments[index];
                                return ListTile(
                                  isThreeLine: true,
                                  title: Text(
                                    '${payment['number']} · ${money(payment['amount'])} so‘m',
                                  ),
                                  subtitle: Text(
                                    '${payment['payment_method_name']} · ${timeText(payment['created_at'])}\n'
                                    '${payment['status'] == 'cancelled' ? 'Bekor qilingan' : 'Qabul qilingan'}',
                                  ),
                                );
                              },
                            ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _CustomerPayment extends StatefulWidget {
  const _CustomerPayment({required this.session, required this.customer});
  final Cashier session;
  final Json customer;

  @override
  State<_CustomerPayment> createState() => _CustomerPaymentState();
}

class _CustomerPaymentState extends State<_CustomerPayment> {
  final amount = TextEditingController();
  final note = TextEditingController();
  late Future<List<Json>> methods = loadMethods();
  int? methodId;
  bool busy = false;
  bool uncertain = false;
  String? error;

  Future<List<Json>> loadMethods() async => (await widget.session.api.list(
    'payment-methods/',
  )).where((method) => method['is_active'] == true).toList();

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || uncertain) return;
    final parsed = num.tryParse(
      amount.text.replaceAll(' ', '').replaceAll(',', '.'),
    );
    if (parsed == null ||
        !parsed.isFinite ||
        parsed <= 0 ||
        minor(parsed) <= 0 ||
        methodId == null) {
      setState(() => error = 'Musbat summa va to‘lov usulini kiriting.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.post('customers/${widget.customer['id']}/pay/', {
        'payment_method': methodId,
        'amount': decimal(minor(parsed)),
        'shift': widget.session.active ? widget.session.shiftId : null,
        'note': note.text.trim(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        uncertain = e is! PosError || e.status == null || e.status! >= 500;
        error = uncertain
            ? 'To‘lov javobi kelmadi. To‘lovlar tarixini tekshiring, keyin davom eting.'
            : '$e';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Qarz to‘lovi'),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${widget.customer['full_name']}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            info('Qarz', '${money(widget.customer['debt_balance'])} so‘m'),
            Text(
              widget.session.active
                  ? 'Smena #${widget.session.shiftId} hisobiga yoziladi'
                  : 'To‘lov smenaga bog‘lanmaydi',
            ),
            const SizedBox(height: 16),
            input(
              controller: amount,
              label: 'To‘lov summasi',
              enabled: !busy && !uncertain,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<Json>>(
              future: methods,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            methods = loadMethods();
                          }),
                    child: const Text('To‘lov usullarini qayta yuklash'),
                  );
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                final available = snapshot.data!;
                if (available.isEmpty) {
                  return const Text('Faol to‘lov usuli yo‘q.');
                }
                return AbsorbPointer(
                  absorbing: busy || uncertain,
                  child: select(
                    available,
                    methodId,
                    (value) => setState(() => methodId = value as int?),
                    label: 'To‘lov usuli',
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            input(
              controller: note,
              label: 'Izoh',
              enabled: !busy && !uncertain,
              lines: 2,
            ),
            if (error != null) ...[
              const SizedBox(height: 16),
              alert(error!, danger: true),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: busy
              ? null
              : uncertain
              ? () => Navigator.pop(context)
              : submit,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: Text(
            uncertain ? 'To‘lovlar tarixini tekshirish' : 'To‘lovni qayd etish',
          ),
        ),
      ),
    ),
  );
}
