import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileReportKind {
  profit('Foyda hisoboti', 'profit', 'report.profit'),
  cashiers('Kassirlar hisoboti', 'cashiers', 'report.cashier'),
  abc('ABC tahlil', 'abc', 'report.sales'),
  stock('Ombor hisoboti', 'stock', 'report.stock');

  const MobileReportKind(this.title, this.route, this.permission);
  final String title;
  final String route;
  final String permission;
}

Future<void> showMobileReport(
  BuildContext context,
  Cashier session,
  MobileReportKind kind,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileReport(session: session, kind: kind),
  ),
);

class MobileReport extends StatefulWidget {
  const MobileReport({super.key, required this.session, required this.kind});
  final Cashier session;
  final MobileReportKind kind;

  @override
  State<MobileReport> createState() => _MobileReportState();
}

class _MobileReportState extends State<MobileReport> {
  late DateTimeRange period;
  late Future<Json> report;
  String grouping = 'product';
  String abcClass = '';
  int deadDays = 30;

  bool get allowed => widget.session.can(widget.kind.permission);
  bool get dated => widget.kind != MobileReportKind.stock;

  @override
  void initState() {
    super.initState();
    final now = DateUtils.dateOnly(DateTime.now());
    period = DateTimeRange(
      start: now.subtract(
        Duration(days: widget.kind == MobileReportKind.abc ? 89 : 29),
      ),
      end: now,
    );
    report = load();
  }

  Future<Json> load() async {
    if (!allowed) return {};
    return map(
      await widget.session.api.get('reports/${widget.kind.route}/', {
        if (dated) 'date_from': isoDate(period.start),
        if (dated) 'date_to': isoDate(period.end),
        if (widget.kind == MobileReportKind.profit) 'group_by': grouping,
        if (widget.kind == MobileReportKind.abc) 'dead_days': deadDays,
      }),
    );
  }

  void reload() => setState(() {
    report = load();
  });

  Future<void> choosePeriod() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: period,
      helpText: 'Hisobot davri',
      saveText: 'Tanlash',
    );
    if (!mounted || selected == null) return;
    setState(() {
      period = selected;
      report = load();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.kind.title),
      actions: [
        if (allowed)
          IconButton(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            tooltip: 'Yangilash',
          ),
      ],
    ),
    body: !allowed
        ? const Center(child: Text('Ushbu hisobotga ruxsat yo‘q.'))
        : SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (dated)
                        OutlinedButton.icon(
                          onPressed: choosePeriod,
                          icon: const Icon(Icons.date_range),
                          label: Text(
                            '${isoDate(period.start)} — ${isoDate(period.end)}',
                          ),
                        )
                      else
                        const Text('Joriy qoldiq bo‘yicha'),
                      if (widget.kind == MobileReportKind.profit)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: grouping,
                          decoration: const InputDecoration(
                            labelText: 'Guruhlash',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'product',
                              child: Text('Tovar bo‘yicha'),
                            ),
                            DropdownMenuItem(
                              value: 'category',
                              child: Text('Kategoriya bo‘yicha'),
                            ),
                            DropdownMenuItem(
                              value: 'day',
                              child: Text('Kun bo‘yicha'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() {
                              grouping = value;
                              report = load();
                            });
                          },
                        ),
                      if (widget.kind == MobileReportKind.abc) ...[
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: abcClass,
                          decoration: const InputDecoration(
                            labelText: 'ABC guruhi',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('Barcha guruhlar'),
                            ),
                            for (final value in ['A', 'B', 'C'])
                              DropdownMenuItem(
                                value: value,
                                child: Text('$value guruh'),
                              ),
                          ],
                          onChanged: (value) => setState(() {
                            abcClass = value ?? '';
                          }),
                        ),
                        DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue: deadDays,
                          decoration: const InputDecoration(
                            labelText: 'Sotuvsiz kunlar',
                          ),
                          items: [
                            for (final days in [7, 30, 60, 90, 180])
                              DropdownMenuItem(
                                value: days,
                                child: Text('$days kun'),
                              ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() {
                              deadDays = value;
                              report = load();
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: FutureBuilder<Json>(
                    future: report,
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
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: reload,
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final data = snapshot.data ?? {};
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        children: switch (widget.kind) {
                          MobileReportKind.profit => profit(data),
                          MobileReportKind.cashiers => cashiers(data),
                          MobileReportKind.abc => abc(data),
                          MobileReportKind.stock => stock(data),
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
  );

  Widget section(String title) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget entry(String title, List<Widget> lines) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          ...lines,
        ],
      ),
    ),
  );

  Widget amount(String label, Object? value) =>
      info(label, '${money(value)} so‘m');
  Widget qty(String label, Object? value) =>
      info(label, quantity(number(value)));
  List<Widget> empty(List<Json> items) =>
      items.isEmpty ? [const Text('Ma’lumot yo‘q')] : [];

  List<Widget> profit(Json data) {
    final summary = map(data['summary']);
    final items = rows(data['rows']);
    return [
      entry('Jami', [
        for (final field in const [
          ('Tushum', 'revenue'),
          ('Tannarx', 'cost'),
          ('Yalpi foyda', 'gross_profit'),
          ('Xarajatlar', 'expenses'),
          ('Hisobdan chiqarishlar', 'write_offs'),
          ('Inventarizatsiya kamomadi', 'inventory_shortage'),
          ('Inventarizatsiya ortiqchasi', 'inventory_surplus'),
          ('Sof foyda', 'net_profit'),
        ])
          amount(field.$1, summary[field.$2]),
      ]),
      section('Foyda tafsiloti'),
      ...empty(items),
      for (final item in items)
        entry('${item['name'] ?? 'Kategoriyasiz'}', [
          if (item['quantity'] != null) qty('Sotilgan', item['quantity']),
          amount('Tushum', item['revenue']),
          amount('Tannarx', item['cost']),
          amount('Foyda', item['profit']),
          if (item['margin_percent'] != null)
            info('Marja', '${item['margin_percent']}%'),
        ]),
      section('Xarajatlar toifasi'),
      for (final item in rows(data['expenses_by_category']))
        entry('${item['category__name'] ?? 'Toifasiz'}', [
          amount('Summa', item['total']),
        ]),
    ];
  }

  List<Widget> cashiers(Json data) {
    final items = rows(data['rows']);
    return [
      ...empty(items),
      for (final item in items)
        entry('${item['cashier']}', [
          qty('Cheklar', item['sales_count']),
          amount('Savdo summasi', item['sales_total']),
          amount('O‘rtacha chek', item['average_check']),
          amount('Chegirmalar', item['discount_total']),
          qty('Bekor qilingan', item['cancelled_count']),
          amount('Qaytarishlar', item['returns_total']),
        ]),
    ];
  }

  List<Widget> abc(Json data) {
    final items = rows(
      data['rows'],
    ).where((row) => abcClass.isEmpty || row['abc'] == abcClass).toList();
    final dead = rows(data['dead_stock']);
    return [
      const Text('A — tushumning 80%, B — keyingi 15%, C — qolgan 5%'),
      section('Tovarlar'),
      ...empty(items),
      for (final item in items)
        entry('${item['abc']} · ${item['name']}', [
          qty('Sotilgan', item['quantity']),
          amount('Tushum', item['revenue']),
          info('Ulush', '${item['share_percent']}%'),
          info('Jamlanma', '${item['cumulative_percent']}%'),
          if (widget.session.can('report.profit')) ...[
            amount('Foyda', item['profit']),
            info('Marja', '${item['margin_percent']}%'),
          ],
        ]),
      section('Qotib qolgan tovarlar'),
      ...empty(dead),
      for (final item in dead)
        entry('${item['name']}', [
          qty('Qoldiq', item['stock_quantity']),
          info(
            'Oxirgi sotuv',
            item['last_sale'] == null
                ? 'Hech qachon'
                : timeText(item['last_sale']),
          ),
        ]),
    ];
  }

  List<Widget> stock(Json data) {
    final low = rows(data['low_stock']);
    final expiring = rows(data['expiring']);
    return [
      entry('Joriy ombor', [
        amount('Ombor qiymati (tannarxda)', data['total_value']),
        qty('Omborda bor tovarlar', data['products_in_stock']),
        info('Kam qolgan', low.length),
        info('Muddati yaqin partiyalar', expiring.length),
      ]),
      section('Kategoriya bo‘yicha qiymat'),
      for (final item in rows(data['by_category']))
        entry('${item['product__category__name'] ?? 'Kategoriyasiz'}', [
          qty('Tovarlar', item['items']),
          amount('Qiymat', item['value']),
        ]),
      section('Kam qolgan tovarlar'),
      ...empty(low),
      for (final item in low)
        entry('${item['name']}', [
          qty('Qoldiq', item['stock_quantity']),
          qty('Minimal', item['min_stock']),
        ]),
      section('Muddati yaqin yoki o‘tgan'),
      ...empty(expiring),
      for (final item in expiring)
        entry('${item['product']} · #${item['batch_id']}', [
          info('Yaroqlilik muddati', item['expiry_date']),
          qty('Qolgan kun', item['days_left']),
          qty('Qoldiq', item['remaining_quantity']),
          amount('Qiymat', item['value']),
        ]),
    ];
  }
}
