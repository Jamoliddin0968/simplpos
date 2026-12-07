import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/domain/cart_line.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

typedef FormContent =
    Widget Function(VoidCallback update, bool busy, VoidCallback submit);

Future<T?> formDialog<T>(
  BuildContext context, {
  required String title,
  required FormContent content,
  required Future<T> Function() save,
  String submitLabel = 'Saqlash',
  bool danger = false,
  double width = 520,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _FormDialog<T>(
      title: title,
      content: content,
      save: save,
      submitLabel: submitLabel,
      danger: danger,
      width: width,
    ),
  );
}

class _FormDialog<T> extends StatefulWidget {
  const _FormDialog({
    required this.title,
    required this.content,
    required this.save,
    required this.submitLabel,
    required this.danger,
    required this.width,
  });
  final String title;
  final FormContent content;
  final Future<T> Function() save;
  final String submitLabel;
  final bool danger;
  final double width;

  @override
  State<_FormDialog<T>> createState() => _FormDialogState<T>();
}

class _FormDialogState<T> extends State<_FormDialog<T>> {
  bool busy = false;
  String? error;
  void update() => setState(() {});

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.save();
      if (mounted) {
        setState(() => busy = false);
        Navigator.pop(context, result);
      }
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
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: modalBody(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error != null) ...[
              alert(error!, danger: true),
              const SizedBox(height: 12),
            ],
            widget.content(update, busy, submit),
          ],
        ),
        width: widget.width,
      ),
      actions: [
        action('Bekor', busy ? null : () => Navigator.pop(context)),
        action(
          widget.submitLabel,
          busy ? null : submit,
          primary: true,
          danger: widget.danger,
        ),
      ],
    ),
  );
}

class SearchResults extends StatefulWidget {
  const SearchResults({
    super.key,
    required this.search,
    required this.label,
    required this.onPick,
    required this.hint,
    this.subtitle,
  });
  final Future<List<Json>> Function(String) search;
  final String Function(Json) label;
  final String Function(Json)? subtitle;
  final ValueChanged<Json> onPick;
  final String hint;

  @override
  State<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<SearchResults> {
  List<Json> results = [];
  Timer? timer;
  int generation = 0;
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  void _load(String query) {
    final current = ++generation;
    timer?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    timer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final response = await widget.search(query);
        if (mounted && current == generation) {
          setState(() {
            results = response;
            busy = false;
          });
        }
      } catch (e) {
        if (mounted && current == generation) {
          setState(() {
            error = '$e';
            busy = false;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      input(
        hint: widget.hint,
        autofocus: true,
        icon: Icons.search,
        change: _load,
        submit: (_) {
          if (!busy && results.isNotEmpty && error == null) {
            widget.onPick(results.first);
          }
        },
      ),
      const SizedBox(height: 10),
      if (busy) const LinearProgressIndicator(),
      Expanded(
        child: error != null || !busy && results.isEmpty
            ? ListView(
                children: [
                  if (error != null)
                    alert(error!, danger: true)
                  else
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Topilmadi'),
                    ),
                ],
              )
            : ListView.separated(
                itemCount: results.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) => ListTile(
                  dense: true,
                  title: Text(widget.label(results[index])),
                  subtitle: widget.subtitle == null
                      ? null
                      : Text(widget.subtitle!(results[index])),
                  onTap: busy ? null : () => widget.onPick(results[index]),
                ),
              ),
      ),
    ],
  );
}

Future<Json?> findProduct(
  BuildContext context,
  Cashier register, {
  Json? initialProduct,
}) => showDialog<Json>(
  context: context,
  builder: (context) => _ProductSearch(register, initialProduct),
);

class _ProductSearch extends StatefulWidget {
  const _ProductSearch(this.session, this.initialProduct);
  final Cashier session;
  final Json? initialProduct;
  @override
  State<_ProductSearch> createState() => _ProductSearchState();
}

class _ProductSearchState extends State<_ProductSearch> {
  Json? picked;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.initialProduct case final product?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) choose(product);
      });
    }
  }

  void add(Json product, Json package) {
    final prices = rows(package['prices']);
    Navigator.pop(context, {
      'product_id': product['id'],
      'product_name': product['name'],
      'package_id': package['id'],
      'package_name': package['name'],
      'ratio': package['ratio'],
      'quantity': 1,
      'unit_price': prices.isEmpty ? 0 : prices.first['price'],
      'stock_quantity': product['stock_quantity'],
      'requires_marking': product['requires_marking'],
      'is_weighted': product['is_weighted'],
    });
  }

  Future<void> choose(Json row) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final product = await widget.session.api.product(row['id']);
      if (!mounted) return;
      final packages = rows(
        product['packages'],
      ).where((p) => p['is_active'] == true).toList();
      if (packages.isEmpty) throw const PosError('Faol qadoq topilmadi.');
      if (packages.length == 1 || product['is_weighted'] == true) {
        add(
          product,
          packages.firstWhere(
            (p) => p['is_base'] == true,
            orElse: () => packages.first,
          ),
        );
      } else {
        FocusScope.of(context).unfocus();
        setState(() => picked = product);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => WorkDialog(
    title: Text(
      defaultTargetPlatform == TargetPlatform.android
          ? 'Tovar qidirish'
          : 'Tovar qidirish (F2)',
    ),
    content: SizedBox(
      width: 720,
      height: 400,
      child: Column(
        children: [
          if (error != null) alert(error!, danger: true),
          if (busy) const LinearProgressIndicator(),
          if (picked != null)
            Expanded(
              child: ListView(
                children: [
                  Text('${picked!['name']} — qadoqni tanlang:'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final pkg in rows(
                        picked!['packages'],
                      ).where((p) => p['is_active'] == true))
                        action(
                          '${pkg['name']}${pkg['is_base'] == true ? '' : ' (×${quantity(number(pkg['ratio']))})'}',
                          () => add(picked!, pkg),
                        ),
                      action('Orqaga', () => setState(() => picked = null)),
                    ],
                  ),
                ],
              ),
            )
          else
            Expanded(
              child: SearchResults(
                hint: 'Nomi, artikul yoki PLU',
                search: widget.session.api.searchProducts,
                label: (r) => '${r['name']}',
                subtitle: (r) =>
                    '${r['barcode'] ?? ''}  ·  ${quantity(number(r['stock_quantity']))}  ·  ${money(r['retail_price'])}',
                onPick: choose,
              ),
            ),
        ],
      ),
    ),
    actions: [action('Yopish', () => Navigator.pop(context))],
  );
}

Future<Json?> findCustomer(
  BuildContext context,
  Cashier session, {
  bool create = true,
  bool debtors = false,
}) async {
  return showDialog<Json>(
    context: context,
    builder: (context) => WorkDialog(
      title: Text(
        debtors
            ? 'Qarzdor mijozni qidiring'
            : defaultTargetPlatform == TargetPlatform.android
            ? 'Mijoz'
            : 'Mijoz (F4)',
      ),
      content: SizedBox(
        width: 480,
        height: 350,
        child: SearchResults(
          hint: 'Ism yoki telefon',
          search: (s) => session.api.searchCustomers(s, debtors: debtors),
          label: (r) => '${r['full_name']} · ${r['phone']}',
          subtitle: (r) => minor(r['debt_balance']) > 0
              ? 'Qarz ${money(r['debt_balance'])}'
              : '',
          onPick: (r) => Navigator.pop(context, r),
        ),
      ),
      actions: [
        action('Bekor', () => Navigator.pop(context)),
        if (!debtors)
          action('Mijozsiz', () => Navigator.pop(context, <String, dynamic>{})),
        if (create && session.can('customer.manage'))
          action('Yangi mijoz', () async {
            var name = '', phone = '';
            final customer = await formDialog<Json>(
              context,
              title: 'Yangi mijoz',
              content: (_, busy, _) => Column(
                children: [
                  input(
                    label: 'F.I.Sh.',
                    autofocus: true,
                    enabled: !busy,
                    change: (s) => name = s,
                  ),
                  const SizedBox(height: 12),
                  input(
                    label: 'Telefon',
                    hint: '+998...',
                    enabled: !busy,
                    change: (s) => phone = s,
                  ),
                ],
              ),
              save: () {
                if (name.trim().isEmpty || phone.trim().isEmpty) {
                  throw const PosError('Ism va telefonni kiriting.');
                }
                return session.api.createCustomer(name.trim(), phone.trim());
              },
            );
            if (context.mounted && customer != null) {
              Navigator.pop(context, customer);
            }
          }, primary: true),
      ],
    ),
  );
}

Future<List<String>?> markProduct(BuildContext context, CartLine line) async {
  final codes = [...line.marks];
  final controller = TextEditingController();
  final need = line.count.round();
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<List<String>>(
    context: context,
    builder: (context) {
      String? error;
      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Markirovka: ${line.name}'),
          content: modalBody(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                info('DataMatrix kodlari', '${codes.length} / $need'),
                if (error != null) alert(error!),
                input(
                  controller: controller,
                  hint: 'Kodni skanerlang',
                  autofocus: true,
                  submit: (raw) {
                    final code = raw.trim();
                    controller.clear();
                    if (code.isEmpty) return;
                    if (codes.contains(code)) {
                      setState(() => error = 'Bu kod allaqachon skanerlangan');
                    } else if (codes.length >= need) {
                      setState(() => error = 'Faqat $need ta kod kerak');
                    } else {
                      setState(() {
                        codes.add(code);
                        error = null;
                      });
                      if (codes.length == need) {
                        Navigator.pop(context, [...codes]);
                      }
                    }
                  },
                ),
                for (final code in codes.toList())
                  ListTile(
                    dense: true,
                    title: Text(code),
                    trailing: IconButton(
                      tooltip: 'O‘chirish',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => codes.remove(code)),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            action('Bekor', () => Navigator.pop(context)),
            action(
              'Saqlash',
              codes.length == need ? () => Navigator.pop(context, codes) : null,
              primary: true,
            ),
          ],
        ),
      );
    },
  );
  final result = navigator.push(route);
  unawaited(route.completed.whenComplete(controller.dispose));
  return result;
}

Future<Json?> approveDiscount(BuildContext context) {
  var username = '', password = '';
  return formDialog<Json>(
    context,
    title: "Menejer tasdig'i",
    submitLabel: 'Tasdiqlash',
    content: (_, busy, submit) => Column(
      children: [
        alert('Chegirma sizning limitingizdan oshdi.'),
        const SizedBox(height: 10),
        input(
          label: 'Menejer logini',
          autofocus: true,
          enabled: !busy,
          change: (s) => username = s,
        ),
        const SizedBox(height: 10),
        input(
          label: 'PIN',
          secret: true,
          enabled: !busy,
          change: (s) => password = s,
          submit: (_) => submit(),
        ),
      ],
    ),
    save: () async {
      if (username.trim().isEmpty || password.isEmpty) {
        throw const PosError('Login va PIN kiriting.');
      }
      return {'approver_username': username.trim(), 'approver_pin': password};
    },
  );
}
