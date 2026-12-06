import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'mobile_customer_detail.dart';
import 'mobile_sale_detail.dart';

Future<void> showMobileCustomerPayments(
  BuildContext context,
  Cashier session, {
  int? customerId,
  String? customerName,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileCustomerPayments(
      session: session,
      customerId: customerId,
      customerName: customerName,
    ),
  ),
);

class MobileCustomerPayments extends StatefulWidget {
  const MobileCustomerPayments({
    super.key,
    required this.session,
    this.customerId,
    this.customerName,
  });

  final Cashier session;
  final int? customerId;
  final String? customerName;

  @override
  State<MobileCustomerPayments> createState() => _MobileCustomerPaymentsState();
}

class _MobileCustomerPaymentsState extends State<MobileCustomerPayments> {
  final search = TextEditingController();
  int page = 1;
  String status = '';
  DateTimeRange? period;
  late Json? customer = widget.customerId == null
      ? null
      : {'id': widget.customerId, 'full_name': widget.customerName};
  late Future<Object?> result = load();

  bool get allowed => widget.session.can('customer.payment');

  Future<Object?> load() async {
    if (!allowed) return null;
    return widget.session.api.get('customer-payments/', {
      'page': page,
      'page_size': 30,
      if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
      if (customer != null) 'customer': customer!['id'],
      if (status.isNotEmpty) 'status': status,
      if (period case final dates?) ...{
        'created_at__date__gte': isoDate(dates.start),
        'created_at__date__lte': isoDate(dates.end),
      },
    });
  }

  void reload({bool reset = false}) => setState(() {
    if (reset) page = 1;
    result = load();
  });

  Future<void> chooseCustomer() async {
    final picked = await showDialog<Json>(
      context: context,
      builder: (dialog) => WorkDialog(
        title: const Text('Mijozni tanlang'),
        content: SizedBox(
          width: 400,
          height: 360,
          child: SearchResults(
            search: (value) async => rows(
              await widget.session.api.get('customers/', {
                'search': value,
                'page_size': 50,
              }),
            ),
            label: (row) => '${row['full_name']}',
            subtitle: (row) => '${row['phone'] ?? ''}',
            hint: 'Ism yoki telefon',
            onPick: (row) => Navigator.pop(dialog, row),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Bekor'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    customer = picked;
    reload(reset: true);
  }

  Future<void> choosePeriod() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: period,
    );
    if (picked == null || !mounted) return;
    period = picked;
    reload(reset: true);
  }

  Future<void> open(Json row) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MobileCustomerPaymentDetail(
          session: widget.session,
          id: row['id'] as int,
        ),
      ),
    );
    if (mounted) reload();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Mijoz to‘lovlari'),
      actions: [
        IconButton(
          tooltip: 'Yangilash',
          onPressed: allowed ? () => reload() : null,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: !allowed
        ? const Center(child: Text('Bu bo‘lim uchun ruxsat yo‘q.'))
        : SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: search,
                        decoration: InputDecoration(
                          labelText: 'Raqam, mijoz yoki telefon',
                          suffixIcon: IconButton(
                            tooltip: 'Qidirish',
                            onPressed: () => reload(reset: true),
                            icon: const Icon(Icons.search),
                          ),
                        ),
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => reload(reset: true),
                      ),
                      if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: status,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Holati',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: '',
                              child: Text('Barchasi'),
                            ),
                            DropdownMenuItem(
                              value: 'active',
                              child: Text('Faol'),
                            ),
                            DropdownMenuItem(
                              value: 'cancelled',
                              child: Text('Bekor qilingan'),
                            ),
                          ],
                          onChanged: (value) {
                            status = value ?? '';
                            reload(reset: true);
                          },
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (widget.customerId == null &&
                                widget.session.can('sale.create'))
                              OutlinedButton.icon(
                                onPressed: chooseCustomer,
                                icon: const Icon(Icons.person_search_outlined),
                                label: Text(
                                  '${customer?['full_name'] ?? 'Mijoz'}',
                                ),
                              ),
                            if (widget.customerId == null && customer != null)
                              TextButton(
                                onPressed: () {
                                  customer = null;
                                  reload(reset: true);
                                },
                                child: const Text('Mijozni tozalash'),
                              ),
                            OutlinedButton.icon(
                              onPressed: choosePeriod,
                              icon: const Icon(Icons.date_range),
                              label: Text(
                                period == null
                                    ? 'Davrni tanlash'
                                    : '${isoDate(period!.start)} — ${isoDate(period!.end)}',
                              ),
                            ),
                            if (period != null)
                              TextButton(
                                onPressed: () {
                                  period = null;
                                  reload(reset: true);
                                },
                                child: const Text('Davrni tozalash'),
                              ),
                          ],
                        ),
                        if (widget.customerName != null)
                          Text(widget.customerName!),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: FutureBuilder<Object?>(
                    future: result,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${snapshot.error}',
                                  textAlign: TextAlign.center,
                                ),
                                OutlinedButton(
                                  onPressed: () => reload(),
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final entries = rows(snapshot.data);
                      final next = map(snapshot.data)['next'] != null;
                      return Column(
                        children: [
                          Expanded(
                            child: entries.isEmpty
                                ? const Center(child: Text('To‘lovlar yo‘q.'))
                                : ListView.builder(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    itemCount: entries.length,
                                    itemBuilder: (context, index) {
                                      final row = entries[index];
                                      return Card(
                                        child: ListTile(
                                          title: Text(
                                            '${row['number']} · ${money(row['amount'])} so‘m',
                                          ),
                                          subtitle: Text(
                                            [
                                              '${row['customer_name']}',
                                              '${row['payment_method_name']} · ${statusName(row['status'])}',
                                              timeText(row['created_at']),
                                            ].join('\n'),
                                          ),
                                          isThreeLine: true,
                                          onTap: () => open(row),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: page > 1
                                        ? () {
                                            page--;
                                            reload();
                                          }
                                        : null,
                                    child: const Text('Oldingi'),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text('$page-sahifa'),
                                ),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: next
                                        ? () {
                                            page++;
                                            reload();
                                          }
                                        : null,
                                    child: const Text('Keyingi'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
  );
}

class MobileCustomerPaymentDetail extends StatefulWidget {
  const MobileCustomerPaymentDetail({
    super.key,
    required this.session,
    required this.id,
  });
  final Cashier session;
  final int id;

  @override
  State<MobileCustomerPaymentDetail> createState() =>
      _MobileCustomerPaymentDetailState();
}

class _MobileCustomerPaymentDetailState
    extends State<MobileCustomerPaymentDetail> {
  late Future<Json> result = load();
  bool busy = false;
  bool uncertain = false;
  String? error;

  Future<Json> load() async {
    if (!widget.session.can('customer.payment')) {
      throw const PosError('Bu bo‘lim uchun ruxsat yo‘q.');
    }
    return map(await widget.session.api.get('customer-payments/${widget.id}/'));
  }

  Future<void> refresh() async {
    final pending = load();
    setState(() {
      result = pending;
      error = null;
    });
    try {
      await pending;
      if (mounted && identical(result, pending)) {
        setState(() => uncertain = false);
      }
    } catch (_) {
      // The FutureBuilder displays the failure and keeps cancellation blocked.
    }
  }

  Future<void> cancel() async {
    if (busy || uncertain || !widget.session.can('customer.manage')) return;
    var reason = '';
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
          title: const Text('To‘lovni bekor qilish'),
          content: TextField(
            maxLines: 2,
            autofocus: true,
            onChanged: (value) => reason = value,
            decoration: const InputDecoration(labelText: 'Sabab'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Yopish'),
            ),
            FilledButton(
              onPressed: () {
                if (reason.trim().isNotEmpty) Navigator.pop(dialog, true);
              },
              child: const Text('Bekor qilishni tasdiqlash'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      await widget.session.api.post('customer-payments/${widget.id}/cancel/', {
        'reason': reason.trim(),
      });
      if (mounted) result = load();
    } catch (problem) {
      if (!mounted) return;
      uncertain =
          problem is! PosError ||
          problem.status == null ||
          problem.status! >= 500;
      error = uncertain
          ? 'Javob kelmadi. Qayta yuborishdan oldin to‘lov holatini yangilang.'
          : '$problem';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Mijoz to‘lovi'),
        automaticallyImplyLeading: !busy,
        actions: [
          IconButton(
            tooltip: 'Yangilash',
            onPressed: busy ? null : refresh,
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
                  onPressed: refresh,
                  child: const Text('Qayta urinish'),
                ),
              );
            }
            final payment = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${payment['number']}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                info('Mijoz', payment['customer_name']),
                info('Summa', '${money(payment['amount'])} so‘m', strong: true),
                info('Usul', payment['payment_method_name']),
                info('Smena', payment['shift']),
                info('Qabul qilgan', payment['received_by_name']),
                info('Holati', statusName(payment['status'])),
                info('Vaqt', timeText(payment['created_at'])),
                info('Izoh', payment['note']),
                if (widget.session.can('sale.create'))
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => showMobileCustomerDetail(
                            context,
                            widget.session,
                            {'id': payment['customer']},
                          ),
                    icon: const Icon(Icons.person_outline),
                    label: const Text('Mijoz kartasi'),
                  ),
                const SizedBox(height: 12),
                Text(
                  'Cheklarga taqsimlangan',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (rows(payment['allocations']).isEmpty)
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Avans'),
                  ),
                for (final allocation in rows(payment['allocations']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${allocation['sale_number']}'),
                    subtitle: Text('${money(allocation['amount'])} so‘m'),
                    trailing: widget.session.can('sale.create')
                        ? const Icon(Icons.chevron_right)
                        : null,
                    onTap: widget.session.can('sale.create')
                        ? () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MobileSaleDetail(
                                session: widget.session,
                                id: allocation['sale_id'] as int,
                              ),
                            ),
                          )
                        : null,
                  ),
                if (error != null) alert(error!, danger: true),
                if (uncertain)
                  OutlinedButton(
                    onPressed: busy ? null : refresh,
                    child: const Text('To‘lov holatini tekshirish'),
                  ),
                if (payment['status'] == 'active' &&
                    widget.session.can('customer.manage'))
                  OutlinedButton(
                    onPressed: busy || uncertain ? null : cancel,
                    child: const Text('To‘lovni bekor qilish'),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
