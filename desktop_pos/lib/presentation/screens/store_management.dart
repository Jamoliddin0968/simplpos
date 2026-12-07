import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/application/checkout.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/dialogs/mobile_shift_admin.dart';
import 'package:simplpos_cashier/presentation/dialogs/receipts.dart';
import 'package:simplpos_cashier/presentation/dialogs/shift_reports.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'mobile_customer_detail.dart';
import 'mobile_customer_editor.dart';
import 'mobile_customer_payments.dart';
import 'mobile_management_filters.dart';
import 'mobile_cash_config.dart';
import 'mobile_cash_journal.dart';
import 'mobile_product_price_history.dart';
import 'mobile_promotions.dart';
import 'mobile_references.dart';
import 'mobile_reports.dart';
import 'mobile_sale_detail.dart';
import 'mobile_stock.dart';
import 'mobile_supplier.dart';
import 'mobile_supplier_returns.dart';
import 'mobile_system.dart';
import 'store_operations.dart';

bool _desktopManagement(BuildContext context) =>
    const {
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }.contains(defaultTargetPlatform) &&
    MediaQuery.sizeOf(context).width >= 960;

class StoreManagement extends StatefulWidget {
  const StoreManagement({
    super.key,
    required this.session,
    required this.onSignOut,
    this.onCashier,
  });

  final Cashier session;
  final VoidCallback onSignOut;
  final VoidCallback? onCashier;

  @override
  State<StoreManagement> createState() => _StoreManagementState();
}

class _StoreManagementState extends State<StoreManagement> {
  String selected = 'Bugun';
  Cashier get session => widget.session;
  StoreOperations get operations => StoreOperations(session);
  bool get canViewSales => session.can('sale.create');
  bool get canViewCustomers => session.can('sale.create');

  @override
  Widget build(BuildContext context) {
    final destinations = <(String, IconData)>[
      ('Bugun', Icons.today_outlined),
      if (session.can('product.view')) ('Ombor', Icons.inventory_2_outlined),
      if (canViewSales) ('Sotuvlar', Icons.receipt_long_outlined),
      if (canViewCustomers) ('Mijozlar', Icons.people_outline),
      ('Bo‘limlar', Icons.grid_view_outlined),
    ];
    final index = destinations.indexWhere((item) => item.$1 == selected);
    final current = index < 0 ? 0 : index;
    final wide = _desktopManagement(context);
    if (wide) return _desktop(destinations, current);
    return Scaffold(
      appBar: AppBar(
        title: Text(current == 0 ? 'Boshqaruv' : destinations[current].$1),
        actions: [
          if (widget.onCashier != null)
            TextButton.icon(
              onPressed: widget.onCashier,
              icon: const Icon(Icons.point_of_sale),
              label: const Text('Kassa'),
            ),
          IconButton(
            onPressed: widget.onSignOut,
            tooltip: 'Chiqish',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              NavigationRail(
                minWidth: 156,
                selectedIndex: current,
                labelType: NavigationRailLabelType.all,
                onDestinationSelected: (value) =>
                    setState(() => selected = destinations[value].$1),
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'SimplPOS',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                destinations: [
                  for (final item in destinations)
                    NavigationRailDestination(
                      icon: Icon(item.$2),
                      label: Text(item.$1),
                    ),
                ],
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: _page(destinations[current].$1),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: current,
              onDestinationSelected: (value) =>
                  setState(() => selected = destinations[value].$1),
              destinations: [
                for (final item in destinations)
                  NavigationDestination(icon: Icon(item.$2), label: item.$1),
              ],
            ),
    );
  }

  Widget _desktop(List<(String, IconData)> destinations, int current) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shopName =
        '${map(session.user?['shop'])['name'] ?? session.store['name'] ?? ''}';
    return Scaffold(
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 171,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(32),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Text(
                      'SimplPOS',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        height: 1.2,
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 27),
                      itemCount: destinations.length,
                      separatorBuilder: (_, index) => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Divider(
                          height: 1,
                          color: colors.outlineVariant.withValues(alpha: .35),
                        ),
                      ),
                      itemBuilder: (context, index) {
                        final selected = current == index;
                        return Material(
                          color: selected ? colors.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(
                              () => this.selected = destinations[index].$1,
                            ),
                            child: Semantics(
                              selected: selected,
                              button: true,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                  horizontal: 4,
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: colors.onSurface,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        destinations[index].$2,
                                        size: 19,
                                        color: colors.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      destinations[index].$1,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: selected
                                                ? colors.onPrimary
                                                : colors.onSurface,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 26),
                    child: TextButton(
                      onPressed: widget.onSignOut,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.logout),
                          const SizedBox(height: 8),
                          Text(
                            'Chiqish',
                            style: TextStyle(color: colors.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(37, 42, 40, 21),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(destinations[current].$2, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          current == 0 ? 'Boshqaruv' : destinations[current].$1,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        if (shopName.isNotEmpty)
                          Text(shopName, style: theme.textTheme.bodyMedium),
                        if (widget.onCashier != null) ...[
                          const SizedBox(width: 24),
                          OutlinedButton.icon(
                            onPressed: widget.onCashier,
                            icon: const Icon(Icons.point_of_sale),
                            label: const Text('Kassa'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(21, 0, 24, 24),
                      child: _page(destinations[current].$1),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page(String title) => switch (title) {
    'Ombor' => _products(embedded: true),
    'Sotuvlar' => _sales(embedded: true),
    'Mijozlar' => _customers(embedded: true),
    'Bo‘limlar' => _sections(),
    _ => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_desktopManagement(context))
          Text(
            '${map(session.user?['shop'])['name'] ?? session.store['name'] ?? session.user?['full_name'] ?? session.user?['username'] ?? ''}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        if (!_desktopManagement(context)) const SizedBox(height: 12),
        if (session.can('report.sales'))
          AsyncDashboard(
            session: session,
            onLowStock: session.can('product.view')
                ? () => _open(
                    _products(
                      filters: const {'low_stock': true},
                      title: 'Qoldig‘i kam tovarlar',
                    ),
                  )
                : null,
            onOverdue: canViewCustomers
                ? () => _open(
                    _customers(
                      filters: const {'overdue': true},
                      title: 'Muddati o‘tgan qarzlar',
                    ),
                  )
                : null,
            onOpenShifts: session.can('report.cashier')
                ? () => _open(_shifts(filters: const {'status': 'open'}))
                : null,
          ),
        const SizedBox(height: 8),
        if (!_desktopManagement(context) && session.can('product.view'))
          _tile(
            'Tovarlar va qoldiq',
            Icons.inventory_2_outlined,
            () => _open(_products()),
          ),
        if (!_desktopManagement(context) && canViewSales)
          _tile('Sotuvlar', Icons.receipt_long_outlined, () => _open(_sales())),
        if (!_desktopManagement(context) && canViewCustomers)
          _tile(
            'Mijozlar va qarzlar',
            Icons.people_outline,
            () => _open(_customers()),
          ),
      ],
    ),
  };

  Widget _sections() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (session.can('product.view'))
        _tile(
          'Tovarlar va qoldiq',
          Icons.inventory_2_outlined,
          () => _open(_products()),
        ),
      if (session.can('product.view'))
        _tile(
          'Ombor qoldiqlari',
          Icons.warehouse_outlined,
          () => showMobileStock(context, session),
        ),
      if (session.can('report.stock')) ...[
        _tile(
          'Partiyalar',
          Icons.layers_outlined,
          () =>
              showMobileStock(context, session, view: MobileStockView.batches),
        ),
        _tile(
          'Ombor harakatlari',
          Icons.swap_vert,
          () => showMobileStock(
            context,
            session,
            view: MobileStockView.movements,
          ),
        ),
      ],
      if (session.can('purchase.create'))
        _tile(
          'Ta’minotchilar',
          Icons.local_shipping_outlined,
          () => _open(
            ManagementList(
              session: session,
              title: 'Ta’minotchilar',
              path: 'suppliers/',
              label: (row) => '${row['name']}',
              description: (row) =>
                  '${row['phone'] ?? ''} · ${money(row['debt_balance'])} so‘m',
              search: true,
              filters: const {'ordering': 'name'},
              create: session.can('supplier.manage')
                  ? (context, row) => editMobileSupplier(context, session, row)
                  : null,
              details: (context, row) => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      MobileSupplier(session: session, supplier: row!),
                ),
              ),
            ),
          ),
        ),
      if (session.can('supplier.payment'))
        _tile(
          'Ta’minotchiga to‘lovlar',
          Icons.payments_outlined,
          () => _open(
            ManagementList(
              session: session,
              title: 'Ta’minotchiga to‘lovlar',
              path: 'supplier-payments/',
              label: (row) => '${row['number']} · ${row['supplier_name']}',
              description: (row) =>
                  '${money(row['amount'])} so‘m · ${statusName(row['status'])}',
              search: true,
              filters: const {},
              details: (context, row) =>
                  showMobileSupplierPayment(context, session, row!),
            ),
          ),
        ),
      if (session.can('supplier.return'))
        _tile(
          'Ta’minotchiga qaytarishlar',
          Icons.assignment_return_outlined,
          () => _open(
            ManagementList(
              session: session,
              title: 'Ta’minotchiga qaytarishlar',
              path: 'supplier-returns/',
              label: (row) => '${row['number']} · ${row['supplier_name']}',
              description: (row) =>
                  '${money(row['total_amount'])} so‘m · ${statusName(row['status'])}',
              search: true,
              filters: const {},
              create: (context, row) =>
                  showMobileSupplierReturn(context, session),
              details: (context, row) =>
                  showMobileSupplierReturn(context, session, document: row),
            ),
          ),
        ),
      if (session.can('purchase.create'))
        _tile(
          'Kirimlar',
          Icons.local_shipping_outlined,
          () => _open(
            ManagementList(
              session: session,
              title: 'Kirimlar',
              path: 'purchases/',
              filterKind: MobileManagementFilterKind.purchases,
              label: (row) => '${row['number']} · ${row['supplier_name']}',
              description: (row) =>
                  '${statusName(row['status'])} · ${money(row['total_amount'])} so‘m',
              search: true,
              filters: const {},
              create: operations.purchase,
              details: operations.purchase,
            ),
          ),
        ),
      if (session.can('inventory.manage'))
        _tile(
          'Inventarizatsiyalar',
          Icons.fact_check_outlined,
          () => _open(
            ManagementList(
              session: session,
              title: 'Inventarizatsiyalar',
              path: 'inventories/',
              label: (row) => '${row['number']}',
              description: (row) =>
                  '${statusName(row['status'])} · ${row['items_count']} qator',
              search: false,
              filters: const {},
              create: operations.inventory,
              details: operations.inventory,
            ),
          ),
        ),
      if (session.can('write_off.create'))
        _tile(
          'Hisobdan chiqarish',
          Icons.remove_circle_outline,
          () => _open(
            ManagementList(
              session: session,
              title: 'Hisobdan chiqarish',
              path: 'write-offs/',
              label: (row) => '${row['number']}',
              description: (row) =>
                  '${statusName(row['status'])} · ${money(row['total_amount'])} so‘m',
              search: true,
              filters: const {},
              create: operations.writeOff,
              details: operations.writeOff,
            ),
          ),
        ),
      if (canViewSales)
        _tile('Sotuvlar', Icons.receipt_long_outlined, () => _open(_sales())),
      if (session.can('sale.return'))
        _tile(
          'Qaytarishlar',
          Icons.undo,
          () => _open(
            ManagementList(
              session: session,
              title: 'Qaytarishlar',
              path: 'sale-returns/',
              filterKind: MobileManagementFilterKind.saleReturns,
              label: (row) => '${row['number']}',
              description: (row) => '${money(row['total_amount'])} so‘m',
              search: true,
              filters: const {},
              details: (context, row) =>
                  showMobileSaleReturnDetail(context, session, row!['id']),
            ),
          ),
        ),
      if (session.can('report.cashier'))
        _tile('Smenalar', Icons.point_of_sale, () => _open(_shifts())),
      if (session.can('product.view'))
        _tile(
          'Aksiyalar',
          Icons.local_offer_outlined,
          () => showMobilePromotions(context, session),
        ),
      if (canViewCustomers)
        _tile(
          'Mijozlar va qarzlar',
          Icons.people_outline,
          () => _open(_customers()),
        ),
      if (session.can('customer.payment'))
        _tile(
          'Mijozlar to‘lovlari',
          Icons.payments_outlined,
          () => showMobileCustomerPayments(context, session),
        ),
      for (final report in MobileReportKind.values)
        if (session.can(report.permission))
          _tile(
            report.title,
            Icons.bar_chart_outlined,
            () => showMobileReport(context, session, report),
          ),
      if (session.can('audit.view'))
        _tile(
          'Audit jurnali',
          Icons.history,
          () => _open(_MobileAudit(session: session)),
        ),
      _tile(
        MobileSystemKind.settings.title,
        Icons.settings_outlined,
        () => showMobileSystem(context, session, MobileSystemKind.settings),
      ),
      if (session.can('user.manage')) ...[
        _tile(
          MobileSystemKind.users.title,
          Icons.manage_accounts_outlined,
          () => showMobileSystem(context, session, MobileSystemKind.users),
        ),
        _tile(
          MobileSystemKind.roles.title,
          Icons.admin_panel_settings_outlined,
          () => showMobileSystem(context, session, MobileSystemKind.roles),
        ),
      ],
      const ListTile(title: Text('Kassa sozlamalari')),
      if (session.can('cash.operation'))
        _tile(
          MobileCashJournalKind.operations.title,
          Icons.swap_vert,
          () => showMobileCashJournal(
            context,
            session,
            MobileCashJournalKind.operations,
          ),
        ),
      if (session.can('expense.manage') || session.can('expense.create'))
        _tile(
          MobileCashJournalKind.expenses.title,
          Icons.money_off,
          () => showMobileCashJournal(
            context,
            session,
            MobileCashJournalKind.expenses,
          ),
        ),
      for (final kind in MobileCashConfigKind.values)
        if (kind.canRead(session))
          _tile(
            kind.title,
            Icons.point_of_sale,
            () => showMobileCashConfig(context, session, kind),
          ),
      if (session.can('product.view')) ...[
        const ListTile(title: Text('Ma’lumotnomalar')),
        for (final kind in MobileReferenceKind.values)
          _tile(
            kind.title,
            Icons.list_alt_outlined,
            () => showMobileReferences(context, session, kind),
          ),
      ],
    ],
  );

  ManagementList _products({
    bool embedded = false,
    Json filters = const {},
    String title = 'Tovarlar va qoldiq',
  }) => ManagementList(
    key: const ValueKey('management-products'),
    session: session,
    title: title,
    path: 'products/',
    label: (row) => '${row['name']}',
    description: (row) =>
        '${row['stock_quantity']} ${row['unit_name']} · ${money(row['retail_price'])} so‘m',
    search: true,
    filters: filters,
    embedded: embedded,
    create: session.can('product.manage') ? operations.product : null,
    details: session.can('product.manage')
        ? operations.product
        : (context, row) => showMobileProductPriceHistory(
            context,
            session,
            row!['id'] as int,
            '${row['name']}',
          ),
  );

  ManagementList _sales({bool embedded = false}) => ManagementList(
    key: const ValueKey('management-sales'),
    session: session,
    title: 'Sotuvlar',
    path: 'sales/',
    filterKind: MobileManagementFilterKind.sales,
    label: (row) => '${row['number']}',
    description: (row) =>
        '${money(row['total_amount'])} so‘m · ${timeText(row['created_at'])}',
    search: true,
    filters: const {},
    embedded: embedded,
    details: (context, row) => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            MobileSaleDetail(session: session, id: row!['id'] as int),
      ),
    ),
  );

  ManagementList _customers({
    bool embedded = false,
    Json filters = const {},
    String title = 'Mijozlar va qarzlar',
  }) => ManagementList(
    key: const ValueKey('management-customers'),
    session: session,
    title: title,
    path: 'customers/',
    filterKind: MobileManagementFilterKind.customers,
    label: (row) => '${row['full_name']}',
    description: (row) =>
        '${row['phone'] ?? ''} · Qarz ${money(row['debt_balance'])} so‘m',
    search: true,
    filters: filters,
    embedded: embedded,
    showDebtFilters: true,
    create: session.can('customer.manage')
        ? (context, _) async {
            await showMobileCustomerEditor(context, session);
          }
        : null,
    details: (context, row) => showMobileCustomerDetail(context, session, row!),
  );

  ManagementList _shifts({Json filters = const {}}) => ManagementList(
    session: session,
    title: 'Smenalar',
    path: 'shifts/',
    filterKind: MobileManagementFilterKind.shifts,
    label: (row) => 'Smena #${row['id']}',
    description: (row) =>
        '${row['cash_register_name'] ?? ''} · ${statusName(row['status'])} · ${timeText(row['opened_at'])}',
    search: false,
    filters: filters,
    details: _shiftDetail,
    create: session.can('shift.open')
        ? (context, _) => openMobileAdminShift(context, session)
        : null,
  );

  Future<void> _shiftDetail(BuildContext context, Json? row) async {
    final id = row!['id'] as int;
    final shift = map(await session.api.get('shifts/$id/'));
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (page) => Scaffold(
          appBar: AppBar(title: Text('Smena #$id')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                info('Holati', statusName(shift['status']), strong: true),
                info('Kassa', shift['cash_register_name']),
                info('Ochgan xodim', shift['opened_by_name']),
                info('Ochilgan', timeText(shift['opened_at'])),
                info(
                  'Boshlang‘ich naqd',
                  '${money(shift['opening_cash'])} so‘m',
                ),
                if (shift['closed_at'] != null) ...[
                  info('Yopgan xodim', shift['closed_by_name']),
                  info('Yopilgan', timeText(shift['closed_at'])),
                  info('Z-hisobot raqami', shift['z_number']),
                ],
                info('Izoh', shift['note']),
                if (shift['status'] == 'open') ...[
                  if (session.can('shift.open'))
                    OutlinedButton(
                      onPressed: () => _changeShift(page, shift, close: false),
                      child: const Text('Kassirni almashtirish'),
                    ),
                  if (session.can('shift.close') && session.can('shift.open'))
                    FilledButton(
                      onPressed: () => _changeShift(page, shift, close: true),
                      child: const Text('Smenani yopish'),
                    ),
                ],
                if (session.can('shift.open'))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.summarize_outlined),
                    label: Text(
                      shift['status'] == 'closed' ? 'Z-hisobot' : 'X-hisobot',
                    ),
                    onPressed: () async {
                      try {
                        final report = await session.api.shiftReport(id);
                        if (page.mounted) await showReport(page, report);
                      } catch (error) {
                        if (page.mounted) toast(page, error);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _changeShift(
    BuildContext context,
    Json shift, {
    required bool close,
  }) async {
    final id = shift['id'] as int;
    final user = session.user?['id'];
    if (user is int &&
        Checkout.hasPendingFor(session.api, session.prefs, id, user)) {
      toast(context, 'Avval kassadagi saqlangan to‘lovni yakunlang.');
      return;
    }
    try {
      if (close) {
        await shiftReport(context, session, close: true, shiftId: id);
      } else {
        await takeMobileAdminShift(context, session, shift);
      }
      if (context.mounted) Navigator.pop(context);
    } catch (error) {
      if (context.mounted) toast(context, error);
    }
  }

  void _open(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Widget _tile(String title, IconData icon, VoidCallback open) => Card(
    child: ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: open,
    ),
  );
}

typedef RecordAction = Future<void> Function(BuildContext, Json?);

class AsyncDashboard extends StatefulWidget {
  const AsyncDashboard({
    super.key,
    required this.session,
    this.onLowStock,
    this.onOverdue,
    this.onOpenShifts,
  });
  final Cashier session;
  final VoidCallback? onLowStock, onOverdue, onOpenShifts;

  @override
  State<AsyncDashboard> createState() => _AsyncDashboardState();
}

class _AsyncDashboardState extends State<AsyncDashboard> {
  late Future<Object?> report = widget.session.api.get('reports/dashboard/');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: report,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return ListTile(
          title: Text('${snapshot.error}'),
          trailing: IconButton(
            onPressed: () => setState(() {
              report = widget.session.api.get('reports/dashboard/');
            }),
            tooltip: 'Qayta urinish',
            icon: const Icon(Icons.refresh),
          ),
        );
      }
      final data = map(snapshot.data);
      final colors = Theme.of(context).colorScheme;
      final desktop = _desktopManagement(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final gap = desktop ? 40.0 : 16.0;
              final cardWidth =
                  (constraints.maxWidth - (wide ? gap * 2 : gap)) /
                  (wide ? 3 : 2);
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: wide ? cardWidth : constraints.maxWidth,
                    child: _metric(
                      'Bugungi savdo',
                      '${money(map(data['today'])['total'])} so‘m',
                      Icons.payments_outlined,
                      detail: 'Cheklar · ${map(data['today'])['count'] ?? 0}',
                      highlighted: !desktop,
                      desktop: desktop,
                      trend: desktop ? rows(data['chart']) : const [],
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _metric(
                      'Oy boshidan savdo',
                      '${money(map(data['month'])['total'])} so‘m',
                      Icons.bar_chart_outlined,
                      desktop: desktop,
                      detail: desktop ? 'Joriy oy' : null,
                      trend: desktop ? rows(data['chart']) : const [],
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _metric(
                      'Mijozlar qarzi',
                      '${money(data['debtors_total'])} so‘m',
                      Icons.account_balance_wallet_outlined,
                      desktop: desktop,
                      detail: desktop
                          ? data.containsKey('debtors_count')
                                ? '${data['debtors_count']} ta mijoz'
                                : 'Jami qarzdorlik'
                          : null,
                    ),
                  ),
                ],
              );
            },
          ),
          if (!desktop && data.containsKey('today_gross_profit'))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: info(
                'Yalpi foyda',
                '${money(data['today_gross_profit'])} so‘m',
              ),
            ),
          SizedBox(height: desktop ? 40 : 20),
          if (desktop)
            _desktopOverview(data)
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onLowStock != null &&
                        data.containsKey('low_stock_count'))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.inventory_2_outlined,
                          color: colors.primary,
                        ),
                        title: const Text('Qoldig‘i kam tovarlar'),
                        subtitle: Text('${data['low_stock_count']} ta tovar'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.onLowStock,
                      ),
                    if (widget.onOverdue != null &&
                        data.containsKey('overdue_count'))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.schedule_outlined,
                          color: colors.primary,
                        ),
                        title: const Text('Muddati o‘tgan qarzlar'),
                        subtitle: Text('${data['overdue_count']} ta sotuv'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.onOverdue,
                      ),
                    if (widget.onOpenShifts != null &&
                        data.containsKey('open_shifts'))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.point_of_sale_outlined,
                          color: colors.primary,
                        ),
                        title: const Text('Ochiq smenalar'),
                        subtitle: Text(
                          '${rows(data['open_shifts']).length} ta smena',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.onOpenShifts,
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => setState(() {
                          report = widget.session.api.get('reports/dashboard/');
                        }),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Yangilash'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (desktop && rows(data['chart']).isNotEmpty) ...[
            const SizedBox(height: 40),
            _salesChart(rows(data['chart'])),
          ],
        ],
      );
    },
  );

  Widget _metric(
    String title,
    String value,
    IconData icon, {
    String? detail,
    bool highlighted = false,
    bool desktop = false,
    List<Json> trend = const [],
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: desktop ? EdgeInsets.zero : null,
      color: highlighted ? colors.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          height: desktop ? 134 : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: desktop ? 16 : null,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (desktop)
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 18, color: colors.onPrimary),
                    )
                  else
                    Icon(icon, size: 20, color: colors.primary),
                ],
              ),
              SizedBox(height: desktop ? 2 : 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: desktop ? FontWeight.w500 : FontWeight.w700,
                  ),
                ),
              ),
              if (desktop) ...[
                const Spacer(),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (detail != null)
                      Expanded(
                        child: Text(
                          detail,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (trend.isNotEmpty) _trendBars(trend),
                  ],
                ),
              ] else if (detail != null) ...[
                const SizedBox(height: 8),
                Text(detail, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _trendBars(List<Json> data) {
    final points = data
        .skip(math.max(0, data.length - 8))
        .map((row) => number(row['total']).toDouble())
        .toList();
    final maximum = points.fold<double>(0, math.max);
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 150,
      height: 44,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final value in points)
            Container(
              width: 6,
              height: maximum > 0 ? math.max(2, value / maximum * 44) : 2,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }

  Widget _desktopOverview(Json data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget overviewRow(
      String title,
      String detail,
      IconData icon,
      VoidCallback? open,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        child: ListTile(
          minVerticalPadding: 16,
          leading: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(icon, color: colors.primary),
          ),
          title: Text(title, style: theme.textTheme.bodyLarge),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(detail),
          ),
          trailing: open == null ? null : const Icon(Icons.chevron_right),
          onTap: open,
        ),
      ),
    );
    final attention = Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'E’tibor kerak',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Yangilash',
                  onPressed: () => setState(
                    () => report = widget.session.api.get('reports/dashboard/'),
                  ),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: ListView(
                children: [
                  if (widget.onLowStock != null &&
                      data.containsKey('low_stock_count'))
                    overviewRow(
                      'Qoldig‘i kam tovarlar',
                      '${data['low_stock_count']} ta tovar',
                      Icons.inventory_2_outlined,
                      widget.onLowStock,
                    ),
                  if (widget.onOverdue != null &&
                      data.containsKey('overdue_count'))
                    overviewRow(
                      'Muddati o‘tgan qarzlar',
                      '${data['overdue_count']} ta sotuv',
                      Icons.schedule_outlined,
                      widget.onOverdue,
                    ),
                  if (data.containsKey('today_gross_profit'))
                    overviewRow(
                      'Yalpi foyda',
                      '${money(data['today_gross_profit'])} so‘m',
                      Icons.payments_outlined,
                      null,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (widget.onOpenShifts == null || !data.containsKey('open_shifts')) {
      return SizedBox(height: 466, child: attention);
    }
    final shifts = rows(data['open_shifts']);
    return SizedBox(
      height: 466,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: attention),
          const SizedBox(width: 40),
          Expanded(
            child: Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Ochiq smenalar',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: widget.onOpenShifts,
                          child: const Text('Barchasi'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: shifts.isEmpty
                          ? const Center(child: Text('Ochiq smena yo‘q'))
                          : ListView(
                              children: [
                                for (final shift in shifts)
                                  overviewRow(
                                    '${shift['cash_register__name'] ?? 'Smena #${shift['id']}'}',
                                    shift['opened_at'] == null
                                        ? 'Smena #${shift['id']}'
                                        : timeText(shift['opened_at']),
                                    Icons.point_of_sale_outlined,
                                    widget.onOpenShifts,
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _salesChart(List<Json> data) {
    final theme = Theme.of(context);
    final totals = data
        .map((row) => double.tryParse('${row['total']}') ?? 0.0)
        .toList();
    final total = totals.fold<double>(0, (sum, value) => sum + value);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Savdo dinamikasi',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Text(
                  'Oxirgi ${data.length} kun',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Jami · ${money(total)} so‘m',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 32),
            Semantics(
              label:
                  'Kunlik savdo. ${data.map((row) => "${row['date']}: ${money(row['total'])} so‘m").join(', ')}',
              child: SizedBox(
                height: 240,
                child: CustomPaint(
                  painter: _SalesChartPainter(
                    totals: totals,
                    color: theme.colorScheme.primary,
                    grid: theme.colorScheme.outlineVariant,
                    labelColor: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${data.first['date'] ?? ''}'),
                Text('${data.last['date'] ?? ''}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SalesChartPainter extends CustomPainter {
  const _SalesChartPainter({
    required this.totals,
    required this.color,
    required this.grid,
    required this.labelColor,
  });
  final List<double> totals;
  final Color color, grid, labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final maximum = totals.fold<double>(0, math.max);
    final scale = maximum > 0 ? maximum : 1;
    final plotWidth = math.max(0.0, size.width - 100);
    for (var index = 0; index <= 4; index++) {
      final y = size.height * index / 4;
      canvas.drawLine(Offset(0, y), Offset(plotWidth, y), gridPaint);
      final label = TextPainter(
        text: TextSpan(
          text: money(maximum * (1 - index / 4)),
          style: TextStyle(fontSize: 12, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 90);
      label.paint(canvas, Offset(plotWidth + 12, y - label.height / 2));
    }
    final path = Path();
    for (var index = 0; index < totals.length; index++) {
      final point = Offset(
        totals.length == 1
            ? plotWidth / 2
            : plotWidth * index / (totals.length - 1),
        size.height * (1 - totals[index] / scale),
      );
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SalesChartPainter oldDelegate) =>
      !listEquals(totals, oldDelegate.totals) ||
      color != oldDelegate.color ||
      grid != oldDelegate.grid ||
      labelColor != oldDelegate.labelColor;
}

class ManagementList extends StatefulWidget {
  const ManagementList({
    super.key,
    required this.session,
    required this.title,
    required this.path,
    required this.label,
    required this.description,
    required this.search,
    required this.filters,
    this.create,
    this.details,
    this.embedded = false,
    this.showDebtFilters = false,
    this.filterKind,
  });

  final Cashier session;
  final String title, path;
  final String Function(Json) label, description;
  final bool search;
  final bool embedded, showDebtFilters;
  final Json filters;
  final MobileManagementFilterKind? filterKind;
  final RecordAction? create, details;

  @override
  State<ManagementList> createState() => _ManagementListState();
}

class _ManagementListState extends State<ManagementList> {
  int page = 1;
  String query = '';
  final desktopSearch = TextEditingController();

  @override
  void dispose() {
    desktopSearch.dispose();
    super.dispose();
  }

  bool busy = false;
  late Json filters = {...widget.filters};
  late String debtFilter = widget.filters['overdue'] == true
      ? 'overdue'
      : widget.filters['has_debt'] == true
      ? 'debt'
      : 'all';
  late Future<Object?> result = load();

  Future<Object?> load() => widget.session.api.get(widget.path, {
    for (final entry in filters.entries)
      if (!widget.showDebtFilters ||
          !{'has_debt', 'overdue'}.contains(entry.key))
        entry.key: entry.value,
    if (widget.showDebtFilters && debtFilter == 'debt') 'has_debt': true,
    if (widget.showDebtFilters && debtFilter == 'overdue') 'overdue': true,
    'page_size': 30,
    'page': page,
    'search': query,
  });

  void reload() => setState(() {
    result = load();
  });

  Future<void> chooseFilters() async {
    final kind = widget.filterKind;
    if (kind == null) return;
    final selected = await showMobileManagementFilters(
      context,
      widget.session,
      kind,
      filters: filters,
    );
    if (!mounted || selected == null) return;
    setState(() {
      filters = selected;
      page = 1;
      result = load();
    });
  }

  Widget filterButton() => IconButton(
    tooltip: 'Filtrlar',
    onPressed: busy ? null : chooseFilters,
    icon: Badge(
      isLabelVisible: filters.isNotEmpty,
      child: const Icon(Icons.filter_list),
    ),
  );

  Future<void> run(RecordAction action, Json? row) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action(context, row);
    } catch (error) {
      if (mounted) toast(context, error);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          result = load();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_desktopManagement(context) && widget.path == 'products/') {
      return _desktopProducts();
    }
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              titleSpacing: 4,
              title: Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              actions: [
                if (widget.filterKind != null) filterButton(),
                IconButton(
                  onPressed: busy ? null : reload,
                  tooltip: 'Yangilash',
                  icon: const Icon(Icons.refresh),
                ),
                if (widget.create case final create?)
                  IconButton(
                    onPressed: busy ? null : () => run(create, null),
                    tooltip: 'Yangi',
                    icon: const Icon(Icons.add),
                  ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.embedded)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (widget.filterKind != null) filterButton(),
                    IconButton(
                      onPressed: busy ? null : reload,
                      tooltip: 'Yangilash',
                      icon: const Icon(Icons.refresh),
                    ),
                    if (widget.create case final create?)
                      Tooltip(
                        message: 'Yangi',
                        excludeFromSemantics: true,
                        child: FilledButton.icon(
                          onPressed: busy ? null : () => run(create, null),
                          icon: const Icon(Icons.add),
                          label: const Text('Yangi'),
                        ),
                      ),
                  ],
                ),
              ),
            if (widget.search)
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: 'Qidirish',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onSubmitted: (value) {
                    query = value.trim();
                    page = 1;
                    reload();
                  },
                ),
              ),
            if (widget.showDebtFilters)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final filter in const [
                      ('all', 'Barchasi'),
                      ('debt', 'Qarzdorlar'),
                      ('overdue', 'Muddati o‘tgan'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(filter.$2),
                          selected: debtFilter == filter.$1,
                          onSelected: busy
                              ? null
                              : (_) {
                                  debtFilter = filter.$1;
                                  page = 1;
                                  reload();
                                },
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: FutureBuilder(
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
                            Text('${snapshot.error}'),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: reload,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Qayta urinish'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final entries = rows(snapshot.data);
                  if (entries.isEmpty) {
                    return const Center(child: Text('Ro‘yxat bo‘sh'));
                  }
                  final next = map(snapshot.data)['next'] != null;
                  return ListView(
                    children: [
                      for (final row in entries)
                        ListTile(
                          title: Text(widget.label(row)),
                          subtitle: Text(widget.description(row)),
                          onTap: busy || widget.details == null
                              ? null
                              : () => run(widget.details!, row),
                          trailing: widget.details == null
                              ? null
                              : const Icon(Icons.chevron_right),
                        ),
                      if (page > 1 || next)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              onPressed: page == 1
                                  ? null
                                  : () {
                                      page--;
                                      reload();
                                    },
                              tooltip: 'Oldingi sahifa',
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Text('$page'),
                            IconButton(
                              onPressed: !next
                                  ? null
                                  : () {
                                      page++;
                                      reload();
                                    },
                              tooltip: 'Keyingi sahifa',
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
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

  Widget _desktopProducts() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: Text(widget.title)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            SizedBox(
              height: 54,
              child: Row(
                children: [
                  FutureBuilder(
                    future: result,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return Text(
                          'Tovarlar va qoldiq',
                          style: theme.textTheme.titleLarge,
                        );
                      }
                      final count = map(snapshot.data)['count'];
                      return Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${count ?? rows(snapshot.data).length}',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(
                              text: count == null
                                  ? ' ta tovar ko‘rsatilmoqda'
                                  : ' ta tovar',
                              style: theme.textTheme.bodyLarge,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: busy ? null : reload,
                    tooltip: 'Yangilash',
                    icon: const Icon(Icons.refresh),
                  ),
                  if (widget.create case final create?) ...[
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(196, 52),
                      ),
                      onPressed: busy ? null : () => run(create, null),
                      icon: const Icon(Icons.add),
                      label: const Text('Yangi tovar'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: MediaQuery.sizeOf(context).width >= 1280 ? 381 : 270,
                    child: SingleChildScrollView(
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Tovarni qidirish',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: desktopSearch,
                                textInputAction: TextInputAction.search,
                                decoration: const InputDecoration(
                                  labelText: 'Qidirish',
                                  prefixIcon: Icon(Icons.search),
                                ),
                                onSubmitted: (value) {
                                  query = value.trim();
                                  page = 1;
                                  reload();
                                },
                              ),
                              const SizedBox(height: 24),
                              Text(
                                'Tovar holati',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final option in const [
                                    (null, 'Barchasi'),
                                    (true, 'Faol'),
                                    (false, 'Nofaol'),
                                  ])
                                    ChoiceChip(
                                      label: Text(option.$2),
                                      selected:
                                          filters['is_active'] == option.$1,
                                      onSelected: busy
                                          ? null
                                          : (_) => setState(() {
                                              if (option.$1 == null) {
                                                filters.remove('is_active');
                                              } else {
                                                filters['is_active'] =
                                                    option.$1;
                                              }
                                              page = 1;
                                              result = load();
                                            }),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 24),
                              Text(
                                'Qoldiq',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              for (final option in const [
                                (false, 'Barchasi'),
                                (true, 'Qoldig‘i kam'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: ChoiceChip(
                                    label: SizedBox(
                                      width: 170,
                                      child: Text(option.$2),
                                    ),
                                    selected:
                                        (filters['low_stock'] == true) ==
                                        option.$1,
                                    onSelected: busy
                                        ? null
                                        : (_) => setState(() {
                                            if (option.$1) {
                                              filters['low_stock'] = true;
                                            } else {
                                              filters.remove('low_stock');
                                            }
                                            page = 1;
                                            result = load();
                                          }),
                                  ),
                                ),
                              const SizedBox(height: 24),
                              DropdownButtonFormField<String>(
                                initialValue: filters['in_stock'] == null
                                    ? 'all'
                                    : filters['in_stock'] == true
                                    ? 'yes'
                                    : 'no',
                                key: ValueKey('stock-${filters['in_stock']}'),
                                decoration: const InputDecoration(
                                  labelText: 'Mavjudligi',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'all',
                                    child: Text('Barchasi'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'yes',
                                    child: Text('Qoldiq mavjud'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'no',
                                    child: Text('Qoldiq yo‘q'),
                                  ),
                                ],
                                onChanged: busy
                                    ? null
                                    : (value) => setState(() {
                                        if (value == 'all') {
                                          filters.remove('in_stock');
                                        } else {
                                          filters['in_stock'] = value == 'yes';
                                        }
                                        page = 1;
                                        result = load();
                                      }),
                              ),
                              const SizedBox(height: 24),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(56),
                                ),
                                onPressed: busy
                                    ? null
                                    : () => setState(() {
                                        filters.clear();
                                        query = '';
                                        desktopSearch.clear();
                                        page = 1;
                                        result = load();
                                      }),
                                child: const Text('Filtrlarni tozalash'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: FutureBuilder(
                      future: result,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('${snapshot.error}'),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: reload,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          );
                        }
                        final entries = rows(snapshot.data);
                        if (entries.isEmpty) {
                          return const Center(child: Text('Ro‘yxat bo‘sh'));
                        }
                        final next = map(snapshot.data)['next'] != null;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ListView(
                            children: [
                              for (
                                var index = 0;
                                index < entries.length;
                                index++
                              )
                                Material(
                                  color: index.isEven
                                      ? colors.surfaceContainerLow
                                      : colors.surfaceContainerHigh,
                                  child: InkWell(
                                    onTap: busy || widget.details == null
                                        ? null
                                        : () => run(
                                            widget.details!,
                                            entries[index],
                                          ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 80,
                                            height: 72,
                                            decoration: BoxDecoration(
                                              color: colors.surface,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Icon(
                                              Icons.inventory_2_outlined,
                                              color: colors.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            flex: 3,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  widget.label(entries[index]),
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  '${entries[index]['stock_quantity'] ?? 0} ${entries[index]['unit_name'] ?? ''}',
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: colors.primary,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (MediaQuery.sizeOf(
                                                context,
                                              ).width >=
                                              1280) ...[
                                            const SizedBox(width: 16),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Holat',
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          color: colors
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    entries[index]['is_active'] ==
                                                            null
                                                        ? '—'
                                                        : entries[index]['is_active'] ==
                                                              true
                                                        ? 'Faol'
                                                        : 'Nofaol',
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 16),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Toifa',
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          color: colors
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '${entries[index]['category_name'] ?? '—'}',
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                          const SizedBox(width: 16),
                                          Expanded(
                                            flex: 2,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Sotuv narxi',
                                                  style:
                                                      theme.textTheme.bodySmall,
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  '${money(entries[index]['retail_price'])} so‘m',
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (widget.details != null)
                                            const Icon(Icons.chevron_right),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (page > 1 || next)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    IconButton(
                                      onPressed: page == 1
                                          ? null
                                          : () {
                                              page--;
                                              reload();
                                            },
                                      tooltip: 'Oldingi sahifa',
                                      icon: const Icon(Icons.chevron_left),
                                    ),
                                    Text('$page'),
                                    IconButton(
                                      onPressed: !next
                                          ? null
                                          : () {
                                              page++;
                                              reload();
                                            },
                                      tooltip: 'Keyingi sahifa',
                                      icon: const Icon(Icons.chevron_right),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileAudit extends StatefulWidget {
  const _MobileAudit({required this.session});

  final Cashier session;

  @override
  State<_MobileAudit> createState() => _MobileAuditState();
}

class _MobileAuditState extends State<_MobileAudit> {
  var filters = <String, Object?>{};

  Future<void> filter() async {
    var actor = '${filters['user'] ?? ''}';
    var action = '${filters['action'] ?? ''}';
    var entity = '${filters['entity_type'] ?? ''}';
    DateTimeRange? range;
    if (filters['created_at__date__gte'] case final String start) {
      range = DateTimeRange(
        start: DateTime.parse(start),
        end: DateTime.parse(filters['created_at__date__lte'] as String),
      );
    }
    final result = await formDialog<Json>(
      context,
      title: 'Audit filtrlari',
      submitLabel: 'Qo‘llash',
      content: (update, busy, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          input(
            label: 'Xodim ID',
            initial: actor,
            enabled: !busy,
            keyboardType: TextInputType.number,
            change: (value) => actor = value,
          ),
          const SizedBox(height: 8),
          input(
            label: 'Amal',
            hint: 'create, update, cancel',
            initial: action,
            enabled: !busy,
            change: (value) => action = value,
          ),
          const SizedBox(height: 8),
          input(
            label: 'Obyekt turi',
            hint: 'Sale',
            initial: entity,
            enabled: !busy,
            change: (value) => entity = value,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text(
              range == null
                  ? 'Davrni tanlash'
                  : '${isoDate(range!.start)} — ${isoDate(range!.end)}',
            ),
            onPressed: busy
                ? null
                : () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                      initialDateRange: range,
                    );
                    if (picked == null || !mounted) return;
                    range = picked;
                    update();
                  },
          ),
          if (range != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      range = null;
                      update();
                    },
              child: const Text('Davrni tozalash'),
            ),
        ],
      ),
      save: () async {
        if (actor.trim().isNotEmpty && (int.tryParse(actor.trim()) ?? 0) < 1) {
          throw const PosError('Xodim ID musbat butun son bo‘lishi kerak.');
        }
        return {
          if (actor.trim().isNotEmpty) 'user': actor.trim(),
          if (action.trim().isNotEmpty) 'action': action.trim(),
          if (entity.trim().isNotEmpty) 'entity_type': entity.trim(),
          if (range case final dates?) ...{
            'created_at__date__gte': isoDate(dates.start),
            'created_at__date__lte': isoDate(dates.end),
          },
        };
      },
    );
    if (mounted && result != null) setState(() => filters = result);
  }

  Future<void> detail(BuildContext context, Json? row) async {
    if (row == null) return;
    const format = JsonEncoder.withIndent('  ');
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Audit tafsilotlari')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                info('Amal', row['action'], strong: true),
                info('Obyekt', '${row['entity_type']} #${row['entity_id']}'),
                info(
                  'Xodim',
                  '${row['user_name'] ?? '—'} · ID ${row['user'] ?? '—'}',
                ),
                info('Vaqt', timeText(row['created_at'])),
                info('IP', row['ip_address']),
                for (final (title, key) in const [
                  ('Eski qiymatlar', 'old_values'),
                  ('Yangi qiymatlar', 'new_values'),
                ])
                  if (row[key] != null) ...[
                    const SizedBox(height: 16),
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    SelectableText(format.convert(row[key])),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.session.can('audit.view')) {
      return const Scaffold(body: Center(child: Text('Ruxsat yo‘q.')));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audit jurnali'),
        actions: [
          IconButton(
            tooltip: 'Audit filtrlari',
            onPressed: filter,
            icon: Badge(
              isLabelVisible: filters.isNotEmpty,
              child: const Icon(Icons.filter_list),
            ),
          ),
          if (filters.isNotEmpty)
            IconButton(
              tooltip: 'Filtrlarni tozalash',
              onPressed: () => setState(() => filters = {}),
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
      body: ManagementList(
        key: ValueKey(filters.toString()),
        session: widget.session,
        title: 'Audit jurnali',
        path: 'audit-logs/',
        label: (row) => '${row['action']} · ${row['entity_type']}',
        description: (row) =>
            '${row['user_name'] ?? '—'} · ${timeText(row['created_at'])}',
        search: false,
        filters: filters,
        embedded: true,
        details: detail,
      ),
    );
  }
}
