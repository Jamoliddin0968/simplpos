import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'camera_scan.dart';
import 'desktop_catalog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/application/checkout.dart';
import 'package:simplpos_cashier/domain/cart_line.dart';
import 'package:simplpos_cashier/features/offline/offline_screen.dart';
import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/dialogs/receipts.dart';
import 'package:simplpos_cashier/presentation/dialogs/payment.dart';
import 'package:simplpos_cashier/presentation/dialogs/cash_operations.dart';
import 'package:simplpos_cashier/presentation/dialogs/returns.dart';
import 'package:simplpos_cashier/presentation/dialogs/shift_reports.dart';

class Terminal extends ConsumerStatefulWidget {
  const Terminal({
    super.key,
    required this.scope,
    this.onManagement,
    this.onSignOut,
  });
  final VoidCallback? onManagement;
  final VoidCallback? onSignOut;
  final CheckoutScope scope;

  @override
  ConsumerState<Terminal> createState() => _TerminalState();
}

class _TerminalState extends ConsumerState<Terminal> {
  Checkout get cart => ref.read(checkoutProvider(widget.scope));
  final scanField = TextEditingController();
  final scanner = FocusNode(debugLabel: 'Shtrix-kod');
  CartLine? selected;
  bool busy = false;
  bool get android => defaultTargetPlatform == TargetPlatform.android;

  Future<void> camera() async {
    final code = await scanWithCamera(context);
    if (code != null && mounted) await scan(code);
  }

  Cashier get s => ref.read(cashierProvider);

  @override
  void initState() {
    super.initState();
    _receiptField = TextEditingController(
      text: cart.receiptDiscount == 0 ? '' : decimal(cart.receiptDiscount),
    );
    HardwareKeyboard.instance.addHandler(_keys);
    focusScanner();
  }

  void focusScanner() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !android && !busy && scanner.canRequestFocus) {
      scanner.requestFocus();
    }
  });

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keys);
    scanner.dispose();
    scanField.dispose();
    _receiptField.dispose();
    super.dispose();
  }

  bool _keys(KeyEvent event) {
    if (event is! KeyDownEvent ||
        busy ||
        android && cart.pendingPayment.isNotEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.f2) {
      unawaited(search());
    } else if (event.logicalKey == LogicalKeyboardKey.f4) {
      unawaited(customer());
    } else if (event.logicalKey == LogicalKeyboardKey.f8 &&
        s.can('sale.return')) {
      unawaited(wrap(() => returnSale(context, s)));
    } else if (event.logicalKey == LogicalKeyboardKey.f9) {
      unawaited(pay());
    } else if (event.logicalKey == LogicalKeyboardKey.delete &&
        scanner.hasFocus &&
        selected != null) {
      remove(selected!);
    } else {
      return false;
    }
    return true;
  }

  Future<void> wrap(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on PosError catch (e) {
      if (mounted) {
        toast(context, e);
        if (e.status == 401) (widget.onSignOut ?? s.signOut)();
      }
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        focusScanner();
      }
    }
  }

  Future<void> add(Json item) async {
    if (number(item['stock_quantity']) <= 0) {
      toast(context, "${item['product_name']}: omborda qoldiq yo'q");
    }
    cart.add(item);
    final line = cart.lines.reversed.firstWhere(
      (l) => l.packageId == item['package_id'],
    );
    if (line.needsMarks && mounted) await mark(line);
  }

  Future<void> mark(CartLine line) async {
    final codes = await markProduct(context, line);
    if (mounted && codes != null) {
      line.marks = codes;
      cart.changed();
    }
  }

  Future<void> scan(String raw) => wrap(() async {
    final code = raw.trim();
    scanField.clear();
    if (code.isEmpty) return;
    final product = await s.api.scanProduct(code, cart.customer?['id']);
    if (mounted) await add(product);
  });

  Future<void> search([Json? product]) => wrap(() async {
    final picked = await findProduct(context, s, initialProduct: product);
    if (picked != null && mounted) await add(picked);
  });

  Future<void> customer() => wrap(() async {
    final choice = await findCustomer(context, s);
    if (choice != null && mounted) {
      cart.customer = choice.isEmpty ? null : choice;
      cart.changed();
    }
  });

  Future<void> approve() async {
    final result = await approveDiscount(context);
    if (mounted && result != null) {
      cart.approver = result;
      cart.refresh();
    }
  }

  Future<void> pay() => wrap(() async {
    if (cart.lines.isEmpty) return;
    if (!(android && cart.pendingPayment.isNotEmpty)) {
      for (final line in cart.lines) {
        if (line.needsMarks) {
          await mark(line);
          return;
        }
      }
      if (cart.needsApproval) {
        await approve();
        return;
      }
      if (cart.error != null) {
        toast(context, cart.error!);
        return;
      }
      if (cart.quote == null || cart.quoting) return;
    }
    final sale = await takePayment(context, s, cart);
    if (sale != null && mounted) {
      selected = null;
      _receiptField.clear();
      await showReceipt(context, s.store, sale);
    }
  });

  void remove(CartLine line) {
    if (selected == line) selected = null;
    cart.lines.remove(line);
    cart.changed();
    focusScanner();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(checkoutProvider(widget.scope));
    if (android) return _mobile();
    if (MediaQuery.sizeOf(context).width >= 1140) return _wideDesktop();
    return Scaffold(
      body: Column(
        children: [
          _header(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final totalsWidth = min(380.0, box.maxWidth * 0.40);
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _left()),
                      const SizedBox(width: 12),
                      SizedBox(width: totalsWidth, child: _right()),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _wideDesktop() {
    final catalog = s.can('product.view');
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 171, child: _desktopSidebar()),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(37, 24, 52, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sotuv',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      Text(
                        "${s.user?['full_name'] ?? s.user?['username'] ?? ''}",
                        style: TextStyle(color: _colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _header(desktopSidebar: true),
                  const SizedBox(height: 20),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 668,
                          child: Column(
                            children: [
                              _scannerToolbar(),
                              const SizedBox(height: 16),
                              Expanded(
                                child: catalog
                                    ? DesktopCatalog(
                                        api: s.api,
                                        onProduct: search,
                                        enabled: !busy,
                                      )
                                    : panel(_table(), padding: EdgeInsets.zero),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 38),
                        Expanded(
                          flex: 474,
                          child: panel(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _right(
                                    showPay: false,
                                    cartCards: catalog,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _desktopPayButton(),
                              ],
                            ),
                            padding: const EdgeInsets.all(26),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _desktopSidebar() {
    Widget item(
      String label,
      IconData icon,
      VoidCallback? onTap, {
      bool active = false,
    }) => Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 12),
      child: Semantics(
        selected: active,
        button: true,
        child: Material(
          color: active ? _colors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 78,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: active
                        ? _colors.onPrimary
                        : _colors.primaryContainer,
                    foregroundColor: _colors.primary,
                    child: Icon(icon, size: 17),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: TextStyle(
                      color: active ? _colors.onPrimary : _colors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Material(
      color: _colors.surfaceContainerLow,
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(28)),
      child: Column(
        children: [
          const SizedBox(height: 28),
          Text(
            'SimplPOS',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: _colors.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 28),
          Expanded(
            child: ListView(
              children: [
                if (widget.onManagement case final open?)
                  item(
                    'Boshqaruv',
                    Icons.dashboard_outlined,
                    busy ||
                            cart.lines.isNotEmpty ||
                            cart.pendingPayment.isNotEmpty
                        ? null
                        : open,
                  ),
                item(
                  'Sotuv',
                  Icons.point_of_sale_outlined,
                  focusScanner,
                  active: true,
                ),
                item(
                  'Cheklar',
                  Icons.receipt_long_outlined,
                  busy ? null : () => wrap(() => history(context, s)),
                ),
                item(
                  'X-hisobot',
                  Icons.description_outlined,
                  busy ? null : () => wrap(() => shiftReport(context, s)),
                ),
              ],
            ),
          ),
          item(
            'Chiqish',
            Icons.logout,
            busy ? null : widget.onSignOut ?? s.signOut,
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }

  Future<void> startOffline() => wrap(() async {
    if (cart.lines.isNotEmpty || cart.pendingPayment.isNotEmpty) {
      toast(context, 'Avval joriy savatni yakunlang.');
      return;
    }
    if (!await confirm(
          context,
          'Tovar qoldig‘i ushbu oflayn smena uchun band qilinadi.',
          'Oflayn rejimni boshlash',
        ) ||
        !mounted) {
      return;
    }
    final sessionExpired = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => OfflineScreen(
          session: s.api,
          cashier: s.user!['id'] as int,
          shift: s.shiftId,
        ),
      ),
    );
    if (sessionExpired == true) (widget.onSignOut ?? s.signOut)();
  });

  void _mobileShiftActions() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SingleChildScrollView(
        child: SafeArea(
          top: false,
          child: _header(afterClose: () => Navigator.pop(context)),
        ),
      ),
    );
  }

  void _mobileCartDetails() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => Consumer(
        builder: (_, ref, _) {
          ref.watch(checkoutProvider(widget.scope));
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SafeArea(top: false, child: _right(showPay: false)),
          );
        },
      ),
    );
  }

  Widget _mobile() {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pending = cart.pendingPayment.isNotEmpty;
    final editingDisabled = busy || pending;
    return Scaffold(
      appBar: AppBar(
        title: Text('Sotuv · ${s.register?['name'] ?? ''}'),
        actions: [
          if (widget.onManagement case final open?)
            TextButton.icon(
              onPressed: busy ? null : open,
              icon: const Icon(Icons.dashboard_outlined),
              label: const Text('Boshqaruv'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!keyboardOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Smena #${s.shiftId} · Onlayn')),
                    if (Platform.isAndroid)
                      TextButton.icon(
                        onPressed: editingDisabled ? null : startOffline,
                        icon: const Icon(Icons.cloud_off_outlined, size: 18),
                        label: const Text('Oflayn kassa'),
                      ),
                  ],
                ),
              ),
            Padding(
              key: const ValueKey('mobile-scanner'),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: input(
                controller: scanField,
                focus: scanner,
                hint: 'Shtrix-kod',
                icon: Icons.qr_code_scanner,
                enabled: !editingDisabled,
                submit: scan,
              ),
            ),
            if (!keyboardOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: 'Kamera',
                        child: OutlinedButton.icon(
                          onPressed: editingDisabled ? null : camera,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('Skanerlash'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Tooltip(
                        message: 'Qidirish',
                        child: OutlinedButton.icon(
                          onPressed: editingDisabled ? null : search,
                          icon: const Icon(Icons.search),
                          label: const Text('Tovar qidirish'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: cart.lines.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.shopping_basket_outlined,
                            size: 40,
                            color: _colors.primary,
                          ),
                          const SizedBox(height: 12),
                          const Text('Tovarni skanerlang yoki qidiring'),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: cart.lines.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final line = cart.lines[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.only(
                            left: 12,
                            right: 4,
                          ),
                          tileColor: _colors.surfaceContainerLow,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          key: ObjectKey(line),
                          title: Text(line.name),
                          subtitle: Text(
                            '${quantity(line.count)} ${line.package} × ${money(line.item['unit_price'])} so‘m',
                          ),
                          onTap: editingDisabled ? null : () => _editLine(line),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                money(
                                  decimal(
                                    (minor(line.item['unit_price']) *
                                                line.count)
                                            .round() -
                                        line.discount,
                                  ),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              IconButton(
                                onPressed: editingDisabled
                                    ? null
                                    : () => remove(line),
                                tooltip: 'O‘chirish',
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            if (pending)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Oldingi sotuvni yakunlang. Terminaldan qayta to‘lov olmang.',
                ),
              ),
            if (cart.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(cart.error!),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!keyboardOpen)
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: editingDisabled ? null : customer,
                            icon: const Icon(Icons.person_outline),
                            label: Text(
                              '${cart.customer?['full_name'] ?? 'Mijoz tanlash'}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: editingDisabled
                                ? null
                                : _mobileCartDetails,
                            icon: const Icon(Icons.receipt_long_outlined),
                            label: const Text('Savat tafsilotlari'),
                          ),
                        ),
                      ],
                    ),
                  FilledButton(
                    onPressed: busy || cart.lines.isEmpty || cart.quoting
                        ? null
                        : pay,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: Text(
                      cart.needsApproval
                          ? 'Chegirmani tasdiqlash'
                          : pending
                          ? cart.salePending
                                ? 'Sotuvni qayta yuborish'
                                : 'Terminal to‘lovini davom ettirish'
                          : 'To‘lash · ${money(decimal(cart.total))} so‘m',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: keyboardOpen
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => wrap(() => history(context, s)),
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('Cheklar'),
                      ),
                    ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: busy ? null : _mobileShiftActions,
                        icon: const Icon(Icons.point_of_sale),
                        label: const Text('Smena amallari'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Future<void> _editLine(CartLine line) => wrap(() async {
    var count = quantity(line.count);
    var discount = decimal(line.discount);
    final canDiscount =
        s.can('sale.discount') || s.can('sale.discount_unlimited');
    final saved = await formDialog<bool>(
      context,
      title: line.name,
      content: (_, disabled, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          input(
            initial: count,
            label: 'Miqdor',
            enabled: !disabled,
            change: (value) => count = value,
          ),
          if (canDiscount)
            input(
              initial: discount,
              label: 'Chegirma',
              enabled: !disabled,
              change: (value) => discount = value,
            ),
        ],
      ),
      save: () async {
        if (number(count) <= 0 || minor(discount) < 0) {
          throw const PosError('Miqdor yoki chegirma noto‘g‘ri.');
        }
        line.count = number(count);
        if (canDiscount) line.discount = minor(discount);
        cart.changed();
        return true;
      },
    );
    if (saved == true && line.needsMarks && mounted) await mark(line);
  });

  VoidCallback? _menuAction(VoidCallback? close, VoidCallback? run) =>
      run == null
      ? null
      : () {
          close?.call();
          run();
        };

  ColorScheme get _colors => Theme.of(context).colorScheme;

  Widget _header({
    VoidCallback? afterClose,
    bool desktopSidebar = false,
  }) => Container(
    decoration: BoxDecoration(
      color: _colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(desktopSidebar ? 12 : 0),
    ),
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '▦  ${s.store['name'] ?? 'POS'}',
              style: TextStyle(
                color: _colors.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            action(
              '${s.register!['name']}',
              busy
                  ? null
                  : _menuAction(afterClose, () => wrap(() => s.choose(null))),
            ),
            Text(
              'Smena #${s.shiftId} · ${timeText(s.shift?['opened_at'])}',
              style: TextStyle(color: _colors.onSurfaceVariant),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.onManagement case final open?
                when !android && !desktopSidebar)
              action(
                'Boshqaruv',
                busy || cart.lines.isNotEmpty || cart.pendingPayment.isNotEmpty
                    ? null
                    : open,
                icon: Icons.dashboard_outlined,
              ),
            if (!desktopSidebar)
              action(
                'Cheklar',
                busy
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() => history(context, s)),
                      ),
                icon: Icons.history,
              ),
            if (s.can('sale.return'))
              action(
                'Qaytarish',
                busy
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() => returnSale(context, s)),
                      ),
                icon: Icons.undo,
                keyHint: android ? null : 'F8',
              ),
            if (s.can('customer.payment'))
              action(
                "Qarz to'lovi",
                busy
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() async {
                          if (await receiveDebt(context, s) == true &&
                              mounted) {
                            toast(context, 'To‘lov qabul qilindi');
                          }
                        }),
                      ),
                icon: Icons.account_balance_wallet_outlined,
              ),
            if (s.can('cash.operation'))
              action(
                'Kirim/chiqim',
                busy
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() async {
                          if (await cashMovement(context, s) == true &&
                              mounted) {
                            toast(context, 'Saqlandi');
                          }
                        }),
                      ),
                icon: Icons.attach_money,
              ),
            if (!desktopSidebar)
              action(
                'X-hisobot',
                busy
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() => shiftReport(context, s)),
                      ),
                icon: Icons.description_outlined,
              ),
            if (s.can('shift.close'))
              action(
                'Smenani yopish',
                busy || cart.pendingPayment.isNotEmpty
                    ? null
                    : _menuAction(
                        afterClose,
                        () => wrap(() => shiftReport(context, s, close: true)),
                      ),
                icon: Icons.lock_outline,
                danger: true,
              ),
            if (!desktopSidebar)
              Text(
                '${s.user!['full_name']?.toString().isNotEmpty == true ? s.user!['full_name'] : s.user!['username']}',
                style: TextStyle(color: _colors.onSurfaceVariant),
              ),
            if (!desktopSidebar)
              IconButton(
                onPressed: busy
                    ? null
                    : _menuAction(afterClose, widget.onSignOut ?? s.signOut),
                icon: Icon(Icons.logout, color: _colors.onSurfaceVariant),
                tooltip: 'Chiqish',
              ),
          ],
        ),
      ],
    ),
  );

  Widget _left() => Column(
    children: [
      _scannerToolbar(),
      const SizedBox(height: 12),
      Expanded(child: panel(_table(), padding: EdgeInsets.zero)),
    ],
  );

  Widget _scannerToolbar() => Row(
    children: [
      Expanded(
        child: input(
          controller: scanField,
          focus: scanner,
          hint: 'Shtrix-kodni skanerlang yoki kiriting, Enter',
          icon: Icons.qr_code_scanner,
          enabled: !busy,
          submit: scan,
        ),
      ),
      const SizedBox(width: 8),
      action(
        'Qidirish',
        busy ? null : search,
        icon: Icons.search,
        keyHint: 'F2',
        height: 44,
      ),
    ],
  );

  Widget _table() {
    final discount = s.can('sale.discount') || s.can('sale.discount_unlimited');
    final quoted = rows(cart.quote?['lines']);
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: max(box.maxWidth, discount ? 650 : 560),
          height: box.maxHeight,
          child: Column(
            children: [
              Container(
                color: _colors.surfaceContainerHigh,
                child: _cells(
                  [
                    const Text('#'),
                    const Text('Tovar'),
                    const Text('Narx'),
                    const Text('Miqdor'),
                    if (discount) const Text('Chegirma'),
                    const Text('Summa'),
                    const SizedBox(),
                  ],
                  discount,
                  heading: true,
                ),
              ),
              Expanded(
                child: cart.lines.isEmpty
                    ? Center(
                        child: Text(
                          'Savat bo‘sh',
                          style: TextStyle(color: _colors.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        itemCount: cart.lines.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final line = cart.lines[index];
                          final quote = quoted.length == cart.lines.length
                              ? quoted[index]
                              : <String, dynamic>{};
                          final price =
                              quote['unit_price'] ?? line.item['unit_price'];
                          return ColoredBox(
                            key: ObjectKey(line),
                            color: identical(selected, line)
                                ? _colors.primaryContainer
                                : _colors.surfaceContainerLow,
                            child: InkWell(
                              onTap: () => setState(() => selected = line),
                              child: _cells([
                                Text('${index + 1}'),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      line.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      line.package,
                                      style: TextStyle(
                                        color: _colors.onSurfaceVariant,
                                        fontSize: 12,
                                      ),
                                    ),
                                    if (line.marked)
                                      TextButton(
                                        onPressed: busy
                                            ? null
                                            : () => wrap(() => mark(line)),
                                        child: Text(
                                          'Markirovka ${line.marks.length} / ${line.count.round()}',
                                        ),
                                      ),
                                  ],
                                ),
                                Text(money(price)),
                                QuantityField(
                                  value: quantity(line.count),
                                  enabled: !busy,
                                  change: (v) {
                                    final n = number(v);
                                    if (n > 0) {
                                      line.count = n;
                                      cart.changed();
                                    }
                                  },
                                  submit: (_) => focusScanner(),
                                ),
                                if (discount)
                                  input(
                                    initial: line.discount == 0
                                        ? ''
                                        : decimal(line.discount),
                                    hint: '0',
                                    enabled: !busy,
                                    change: (v) {
                                      line.discount = minor(v);
                                      cart.changed();
                                    },
                                  ),
                                Text(
                                  money(
                                    quote['total'] ??
                                        (number(price) * line.count),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                IconButton(
                                  onPressed: busy ? null : () => remove(line),
                                  tooltip: 'O‘chirish',
                                  color: _colors.error,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                  ),
                                ),
                              ], discount),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cells(List<Widget> cells, bool discounted, {bool heading = false}) {
    final specs = [35, 0, 92, 90, if (discounted) 104, 100, 42];
    final wrapped = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
      child: Row(
        children: [
          for (var index = 0; index < cells.length; index++)
            if (specs[index] == 0)
              Expanded(child: cells[index])
            else
              SizedBox(
                width: specs[index].toDouble(),
                child: Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: cells[index],
                ),
              ),
        ],
      ),
    );
    return heading
        ? DefaultTextStyle.merge(
            style: const TextStyle(fontWeight: FontWeight.w600),
            child: wrapped,
          )
        : wrapped;
  }

  Widget _cartCards() {
    final quotes = rows(cart.quote?['lines']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Joriy chek', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (cart.lines.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Savat bo‘sh'),
          )
        else
          for (final (index, line) in cart.lines.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: identical(selected, line)
                    ? _colors.primaryContainer
                    : _colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
                child: ListTile(
                  key: ObjectKey(line),
                  leading: CircleAvatar(
                    radius: 13,
                    backgroundColor: _colors.primary,
                    foregroundColor: _colors.onPrimary,
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  title: Text(line.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${quantity(line.count)} ${line.package}'),
                      if (line.marked)
                        TextButton(
                          onPressed: busy ? null : () => wrap(() => mark(line)),
                          child: Text(
                            'Markirovka ${line.marks.length} / ${line.count.round()}',
                          ),
                        ),
                    ],
                  ),
                  onTap: busy
                      ? null
                      : () {
                          setState(() => selected = line);
                          _editLine(line);
                        },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        money(
                          (quotes.length == cart.lines.length
                                  ? quotes[index]['total']
                                  : null) ??
                              (number(line.item['unit_price']) * line.count),
                        ),
                      ),
                      IconButton(
                        onPressed: busy ? null : () => remove(line),
                        tooltip: 'O‘chirish',
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _right({bool showPay = true, bool cartCards = false}) => ListView(
    padding: EdgeInsets.zero,
    children: [
      if (cartCards) _cartCards(),
      panel(
        cart.customer == null
            ? action(
                'Mijoz tanlash',
                busy ? null : customer,
                keyHint: android ? null : 'F4',
                icon: Icons.person_outline,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  info(
                    '${cart.customer!['full_name']}',
                    cart.customer!['phone'],
                    strong: true,
                  ),
                  if (minor(cart.customer!['debt_balance']) != 0)
                    info('Qarz', money(cart.customer!['debt_balance'])),
                  if (cart.customer!['debt_limit'] != null)
                    info('Limit', money(cart.customer!['debt_limit'])),
                  Wrap(
                    spacing: 8,
                    children: [
                      action("O'zgartirish", busy ? null : customer),
                      action(
                        '×',
                        busy
                            ? null
                            : () {
                                cart.customer = null;
                                cart.changed();
                              },
                        danger: true,
                      ),
                    ],
                  ),
                ],
              ),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cartCards
              ? _colors.surfaceContainerHigh
              : _colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            info(
              'Pozitsiyalar',
              '${cart.lines.length} ta · ${quantity(cart.lines.fold<num>(0, (n, l) => n + (l.weighted ? 1 : l.count)))}',
            ),
            info('Oraliq summa', money(cart.quote?['subtotal'])),
            if (!cartCards || minor(cart.quote?['items_discount']) != 0)
              info(
                'Aksiya va chegirmalar',
                '−${money(cart.quote?['items_discount'])}',
              ),
            if (cart.quote?['receipt_promotion'] != null)
              info(
                'Aksiya: ${cart.quote!['receipt_promotion']}',
                '−${money(decimal(minor(cart.quote!['receipt_discount']) - cart.receiptDiscount))}',
              ),
            if (s.can('sale.discount') || s.can('sale.discount_unlimited'))
              Row(
                children: [
                  const Expanded(child: Text('Chek chegirmasi')),
                  SizedBox(
                    width: 116,
                    child: input(
                      controller: _receiptField,
                      hint: '0',
                      enabled: !busy,
                      change: (v) {
                        cart.receiptDiscount = minor(v);
                        cart.changed();
                      },
                    ),
                  ),
                ],
              ),
            if (minor(cart.quote?['vat_amount']) > 0)
              info('shu jumladan QQS', money(cart.quote!['vat_amount'])),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'JAMI',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                if (cart.quoting && cart.quote == null)
                  const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Flexible(
                    child: Text(
                      money(cart.quote?['total']),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
            if (cart.approver != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Chegirma tasdiqlandi: ${cart.approver!['approver_username']}',
                      style: TextStyle(color: _colors.tertiary),
                    ),
                  ),
                  IconButton(
                    onPressed: busy
                        ? null
                        : () {
                            cart.approver = null;
                            cart.refresh();
                          },
                    icon: const Icon(Icons.close),
                    tooltip: 'Tasdiqni olib tashlash',
                  ),
                ],
              ),
            if (cart.error != null) ...[
              const SizedBox(height: 10),
              alert(cart.error!, danger: !cart.needsApproval),
              if (cart.needsApproval)
                action('Tasdiqlash', busy ? null : () => wrap(approve)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (showPay) _desktopPayButton(),
      const SizedBox(height: 8),
      action(
        'Chekni tozalash',
        busy || cart.lines.isEmpty
            ? null
            : () => wrap(() async {
                if (await confirm(
                      context,
                      'Chekni tozalaysizmi?',
                      'Tozalash',
                    ) &&
                    mounted) {
                  selected = null;
                  _receiptField.clear();
                  cart.clear();
                }
              }),
        danger: true,
      ),
      const SizedBox(height: 10),
      if (showPay)
        Text(
          'F2 — Qidirish · F4 — Mijoz · F8 — Qaytarish · F9 — To‘lash · Del — Qatorni o‘chirish',
          style: TextStyle(fontSize: 12, color: _colors.onSurfaceVariant),
        ),
    ],
  );

  Widget _desktopPayButton() => action(
    "To'lash",
    busy || cart.lines.isEmpty || cart.error != null && !cart.needsApproval
        ? null
        : pay,
    primary: true,
    keyHint: 'F9',
    height: 58,
  );

  late final TextEditingController _receiptField;
}
