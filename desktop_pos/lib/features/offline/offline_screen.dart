import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/data/pos_api.dart';
import 'package:simplpos_cashier/presentation/screens/camera_scan.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

import 'offline_store.dart';
import 'offline_sync.dart';

class OfflineScreen extends StatefulWidget {
  const OfflineScreen({
    super.key,
    this.session,
    this.cashier,
    this.shift,
    this.store,
    this.apiFactory,
  });

  final PosApi? session;
  final int? cashier;
  final int? shift;
  final OfflineStore? store;
  final PosApi Function(String)? apiFactory;

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  late final store = widget.store ?? OfflineStore.device;
  late final sync = OfflineSync(store);
  final search = TextEditingController();
  final reference = TextEditingController();
  PosApi? authenticated;
  bool sessionRejected = false;
  Json? lease;
  Json snapshot = {};
  Json stock = {};
  Json basket = {};
  List<Json> history = [];
  int? methodId;
  int pendingCount = 0;
  bool busy = true;
  bool syncing = false;
  bool initialized = false;
  bool newCardAttempt = false;
  String? error;
  Timer? timer;

  PosApi? get api => authenticated ?? (sessionRejected ? null : widget.session);
  bool get cardDraft => lease?['draft'] != null;
  bool get locked => busy || cardDraft || lease?['sealed'] == 1;
  List<Json> get catalog => rows(snapshot['catalog']);
  List<Json> get methods => rows(snapshot['methods']);
  int get total => catalog.fold(
    0,
    (value, row) =>
        value +
        minor(row['price']) * (basket['${row['package_id']}'] as int? ?? 0),
  );

  @override
  void initState() {
    super.initState();
    unawaited(initialize());
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && !busy && !syncing && api != null && pendingCount > 0) {
        unawaited(upload(quiet: true));
      }
    });
  }

  Future<void> initialize() async {
    try {
      if (widget.session != null) {
        await withSession(
          (api) => sync.activate(api, widget.cashier!, widget.shift!),
        );
      }
      await refresh(restoreDraft: true);
      initialized = true;
    } catch (e) {
      lease = await store.state();
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh({bool restoreDraft = false}) async {
    final current = await store.state();
    final outbox = await store.history();
    final available = await store.available();
    if (!mounted) return;
    setState(() {
      lease = current;
      snapshot = map(jsonDecode(current?['snapshot'] as String? ?? '{}'));
      stock = available;
      history = outbox;
      pendingCount = outbox.where((row) => row['receipt'] == null).length;
      methodId ??= methods.firstOrNull?['id'] as int?;
      if (restoreDraft && current?['draft'] != null) {
        final draft = map(jsonDecode(current!['draft'] as String));
        basket = map(draft['items']);
        methodId = draft['method'] as int;
      }
    });
  }

  Future<void> execute(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<PosApi?> connect() async {
    if (api != null) return api;
    final source = lease;
    if (source == null) return null;
    String username = '', password = '';
    final client = await showDialog<PosApi>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => _ReconnectDialog(
        onLogin: () async {
          final client = (widget.apiFactory ?? PosApi.new)(
            (source['server'] as String).split('#').first,
          );
          try {
            final user = await client.login(username.trim(), password);
            if (user['id'] != source['cashier'] ||
                client.shopScope != source['server']) {
              throw const PosError('Smenani ochgan kassir bilan kiring.');
            }
            return client;
          } catch (_) {
            client.close();
            rethrow;
          }
        },
        username: (value) => username = value,
        password: (value) => password = value,
      ),
    );
    if (!mounted) {
      client?.close();
      return null;
    }
    if (client != null) setState(() => authenticated = client);
    return client;
  }

  void rejectSession() {
    authenticated?.close();
    authenticated = null;
    sessionRejected = true;
  }

  Future<void> withSession(
    Future<void> Function(PosApi) action, {
    bool quiet = false,
  }) async {
    final client = quiet ? api : await connect();
    if (client == null) return;
    try {
      await action(client);
    } on PosError catch (error) {
      if (error.status != 401) rethrow;
      rejectSession();
      lease = await store.state();
      if (quiet || !mounted) rethrow;
      final renewed = await connect();
      if (renewed == null) return;
      try {
        await action(renewed);
      } on PosError catch (retryError) {
        if (retryError.status == 401) rejectSession();
        rethrow;
      }
    }
  }

  Future<void> upload({bool quiet = false}) async {
    if (syncing || busy) return;
    setState(() {
      syncing = true;
      if (!quiet) error = null;
    });
    try {
      await withSession(sync.upload, quiet: quiet);
      await refresh();
    } catch (e) {
      await refresh();
      if (mounted && (!quiet || (e is PosError && e.status != null))) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted) setState(() => syncing = false);
    }
  }

  Future<void> release() => execute(() async {
    if (cardDraft || basket.isNotEmpty) {
      throw const PosError('Avval savatni yoki terminal to‘lovini yakunlang.');
    }
    await withSession(sync.release);
    final released = await store.state() == null;
    if (mounted && released) {
      Navigator.pop(
        context,
        widget.session != null && sessionRejected ? true : null,
      );
    }
  });

  int left(Json product) {
    final id = product['product_id'];
    final consumed = catalog
        .where((item) => item['product_id'] == id)
        .fold<int>(
          0,
          (value, item) =>
              value +
              (basket['${item['package_id']}'] as int? ?? 0) *
                  (number(item['ratio']) * 1000).round(),
        );
    return ((stock['$id'] as int? ?? 0) - consumed) ~/
        (number(product['ratio']) * 1000).round();
  }

  void add(Json row) {
    if (locked) return;
    if (left(row) < 1) {
      toast(context, 'Qoldiq yetarli emas');
      return;
    }
    final key = '${row['package_id']}';
    setState(() {
      basket[key] = (basket[key] as int? ?? 0) + 1;
      search.clear();
    });
  }

  void barcode(String value) {
    final row = catalog
        .where((row) => (row['barcodes'] as List).contains(value.trim()))
        .firstOrNull;
    if (row == null) {
      toast(context, 'Shtrix-kod oflayn katalogda topilmadi');
    } else {
      add(row);
    }
  }

  Future<void> pay() => execute(() async {
    final method = methods.firstWhere((method) => method['id'] == methodId);
    if (method['type'] == 'card' && !cardDraft) {
      await store.holdCard(basket, methodId!);
      newCardAttempt = true;
      await refresh();
      return;
    }
    final receipt = await store.record(basket, methodId!, reference.text);
    basket = {};
    reference.clear();
    newCardAttempt = false;
    await refresh();
    if (mounted) {
      toast(
        context,
        'Oflayn sotuv #${receipt['sequence']} qurilmada saqlandi.',
      );
    }
  });

  @override
  void dispose() {
    timer?.cancel();
    authenticated?.close();
    search.dispose();
    reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final filtered = catalog.where(
      (row) =>
          '${row['name']} ${row['package']} ${(row['barcodes'] as List).join(' ')}'
              .toLowerCase()
              .contains(query),
    );
    final method = methods.where((row) => row['id'] == methodId).firstOrNull;
    final pendingTotals = <Object?, int>{};
    for (final sale in history.where((row) => row['receipt'] == null)) {
      for (final payment in rows(sale['payments'])) {
        final id = payment['payment_method_id'];
        pendingTotals.update(
          id,
          (total) => total + minor(payment['amount']),
          ifAbsent: () => minor(payment['amount']),
        );
      }
    }
    return PopScope(
      canPop: !busy && lease == null,
      child: Scaffold(
        bottomNavigationBar:
            initialized && lease?['sealed'] != 1 && basket.isNotEmpty
            ? SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Jami: ${money(decimal(total))} so‘m',
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    FilledButton(
                      onPressed: busy || syncing ? null : pay,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      child: Text(
                        cardDraft
                            ? 'Tasdiqlangan to‘lovni saqlash'
                            : method?['type'] == 'card'
                            ? 'Terminal to‘lovini boshlash'
                            : 'Naqd sotuvni saqlash',
                      ),
                    ),
                  ],
                ),
              )
            : null,
        appBar: AppBar(
          title: const Text('Oflayn kassa'),
          automaticallyImplyLeading: !busy && lease == null,
          actions: [
            IconButton(
              onPressed: busy || syncing || snapshot.isEmpty ? null : upload,
              icon: const Icon(Icons.sync),
              tooltip: 'Sotuvlarni yuborish',
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (busy || syncing) const LinearProgressIndicator(),
              if (error != null) alert(error!, danger: true),
              if (!initialized || snapshot.isEmpty) ...[
                if (!busy)
                  FilledButton(
                    onPressed: () async {
                      if (lease == null && widget.session == null) {
                        if (context.mounted) Navigator.pop(context);
                        return;
                      }
                      if (widget.session == null) {
                        await execute(() async {
                          final client = await connect();
                          if (client == null) return;
                          await sync.activate(
                            client,
                            lease!['cashier'] as int,
                            lease!['shift_id'] as int,
                          );
                          await refresh(restoreDraft: true);
                          if (mounted) setState(() => initialized = true);
                        });
                      } else {
                        setState(() {
                          busy = true;
                          error = null;
                        });
                        await initialize();
                      }
                    },
                    child: const Text('Qayta urinish'),
                  ),
              ] else ...[
                Text(
                  'Smena #${snapshot['shift_id']} · Yuborilmagan: $pendingCount',
                ),
                if (pendingTotals.isNotEmpty) ...[
                  const Text(
                    'Shu qurilmadan yuborilishi kutilayotgan to‘lovlar',
                  ),
                  for (final entry in pendingTotals.entries)
                    Text(
                      '${methods.where((row) => row['id'] == entry.key).firstOrNull?['name'] ?? 'To‘lov usuli #${entry.key}'}: '
                      '${money(decimal(entry.value))} so‘m',
                    ),
                ],
                Text(
                  'Oflayn sotuv muddati: ${timeText(snapshot['expires_at'])}',
                ),
                const SizedBox(height: 12),
                if (lease?['sealed'] != 1) ...[
                  if (!cardDraft) ...[
                    TextField(
                      controller: search,
                      enabled: !locked,
                      decoration: InputDecoration(
                        labelText: 'Tovar nomi yoki shtrix-kod',
                        suffixIcon: IconButton(
                          onPressed: locked
                              ? null
                              : () async {
                                  final code = await scanWithCamera(context);
                                  if (mounted && code != null) barcode(code);
                                },
                          icon: const Icon(Icons.qr_code_scanner),
                          tooltip: 'Kamera',
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: barcode,
                    ),
                  ],
                  if (basket.isNotEmpty) ...[
                    const Divider(),
                    for (final row in catalog.where(
                      (row) => basket.containsKey('${row['package_id']}'),
                    ))
                      ListTile(
                        title: Text(
                          '${row['name']} · ${basket['${row['package_id']}']} ta',
                        ),
                        trailing: IconButton(
                          onPressed: locked
                              ? null
                              : () => setState(() {
                                  final key = '${row['package_id']}';
                                  final count = basket[key] as int;
                                  if (count <= 1) {
                                    basket.remove(key);
                                  } else {
                                    basket[key] = count - 1;
                                  }
                                }),
                          icon: const Icon(Icons.remove_circle_outline),
                          tooltip: 'Kamaytirish',
                        ),
                      ),
                    if (!cardDraft)
                      AbsorbPointer(
                        absorbing: busy || syncing,
                        child: select(methods, methodId, (value) {
                          if (value is int) setState(() => methodId = value);
                        }, label: 'To‘lov usuli'),
                      ),
                    if (cardDraft) ...[
                      alert(
                        newCardAttempt
                            ? 'Terminalda ${money(decimal(total))} so‘m to‘lang. Terminal tasdiqlagach, raqamini kiriting.'
                            : 'Avval terminaldagi oldingi to‘lov holatini tekshiring. Tasdiqlangan to‘lovni takrorlamang.',
                      ),
                      TextField(
                        controller: reference,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: 'Terminal tranzaksiya raqami',
                        ),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => execute(() async {
                                if (!await confirm(
                                  context,
                                  'Terminalda pul yechilmaganini tekshirdingizmi?',
                                  'Pul yechilmagan',
                                )) {
                                  return;
                                }
                                await store.cancelCard();
                                newCardAttempt = false;
                                reference.clear();
                                await refresh();
                              }),
                        child: const Text('Terminal to‘lovini bekor qilish'),
                      ),
                    ],
                  ],
                  if (!cardDraft)
                    for (final row in filtered.take(12))
                      ListTile(
                        title: Text('${row['name']} · ${row['package']}'),
                        subtitle: Text(
                          '${money(row['price'])} so‘m · ${left(row)} ta',
                        ),
                        trailing: const Icon(Icons.add),
                        onTap: locked || left(row) < 1 ? null : () => add(row),
                      ),
                ],
                const Divider(),
                for (final row in history)
                  ListTile(
                    title: Text('Sotuv #${row['sequence']}'),
                    subtitle: Text(
                      '${timeText(row['occurred_at'])} · ${row['receipt'] ?? 'Qurilmada saqlandi'}',
                    ),
                    dense: true,
                  ),
                OutlinedButton(
                  onPressed: busy || syncing ? null : release,
                  child: const Text(
                    'Sotuvlarni yuborish va oflayn rejimni yakunlash',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReconnectDialog extends StatefulWidget {
  const _ReconnectDialog({
    required this.onLogin,
    required this.username,
    required this.password,
  });
  final Future<PosApi> Function() onLogin;
  final ValueChanged<String> username, password;

  @override
  State<_ReconnectDialog> createState() => _ReconnectDialogState();
}

class _ReconnectDialogState extends State<_ReconnectDialog> {
  bool busy = false;
  String? error;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Sotuvlarni yuborish uchun kiring'),
      content: modalBody(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error != null) alert(error!, danger: true),
            input(label: 'Login', enabled: !busy, change: widget.username),
            const SizedBox(height: 8),
            input(
              label: 'Parol',
              enabled: !busy,
              secret: true,
              change: widget.password,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Bekor'),
        ),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() {
                    busy = true;
                    error = null;
                  });
                  try {
                    final client = await widget.onLogin();
                    if (context.mounted) {
                      Navigator.pop(context, client);
                    } else {
                      client.close();
                    }
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        busy = false;
                        error = '$e';
                      });
                    }
                  }
                },
          child: const Text('Kirish'),
        ),
      ],
    ),
  );
}
