import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileCashConfigKind {
  registers('Kassalar', 'cash-registers/', 'shift.open', 'cashbox.manage'),
  methods('To‘lov usullari', 'payment-methods/', null, 'cashbox.manage'),
  expenseCategories(
    'Xarajat turlari',
    'expense-categories/',
    'expense.create',
    'expense.manage',
  );

  const MobileCashConfigKind(
    this.title,
    this.path,
    this.readPermission,
    this.writePermission,
  );
  final String title;
  final String path;
  final String? readPermission;
  final String writePermission;

  bool canRead(Cashier session) =>
      readPermission == null || session.can(readPermission!);
}

Future<void> showMobileCashConfig(
  BuildContext context,
  Cashier session,
  MobileCashConfigKind kind,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileCashConfig(session: session, kind: kind),
  ),
);

class MobileCashConfig extends StatefulWidget {
  const MobileCashConfig({
    super.key,
    required this.session,
    required this.kind,
  });
  final Cashier session;
  final MobileCashConfigKind kind;

  @override
  State<MobileCashConfig> createState() => _MobileCashConfigState();
}

class _MobileCashConfigState extends State<MobileCashConfig> {
  late Future<List<Json>> result = load();
  String query = '';
  bool activeOnly = false;
  bool opening = false;

  Future<List<Json>> load() async {
    if (!widget.kind.canRead(widget.session)) {
      throw const PosError('Ushbu bo‘limga ruxsatingiz yo‘q.');
    }
    final user = widget.session.user;
    final entries = await widget.session.api.list(widget.kind.path);
    if (!mounted || !identical(user, widget.session.user)) return entries;
    if (widget.kind == MobileCashConfigKind.methods) {
      widget.session.methods = entries
          .where((row) => row['is_active'] == true)
          .toList();
    } else if (widget.kind == MobileCashConfigKind.registers) {
      widget.session.registers = entries
          .where((row) => row['is_active'] == true)
          .toList();
      final selected = widget.session.register;
      if (selected != null) {
        final updated = entries
            .where((row) => row['id'] == selected['id'])
            .firstOrNull;
        if (updated != null) widget.session.register = updated;
      }
    }
    return entries;
  }

  void reload() => setState(() {
    result = load();
  });

  Future<void> open(Json? record, List<Json> entries) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _CashConfigEditor(
            session: widget.session,
            kind: widget.kind,
            record: record,
            entries: entries,
          ),
        ),
      );
      if (mounted) reload();
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.kind.title),
      actions: [
        IconButton(
          tooltip: 'Yangilash',
          onPressed: opening ? null : reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: !widget.kind.canRead(widget.session)
          ? const Center(child: Text('Ushbu bo‘limga ruxsatingiz yo‘q.'))
          : FutureBuilder<List<Json>>(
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
                          OutlinedButton(
                            onPressed: reload,
                            child: const Text('Qayta urinish'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final entries = snapshot.data!;
                final filtered = entries
                    .where(
                      (row) =>
                          (!activeOnly || row['is_active'] == true) &&
                          '${row['name']}'.toLowerCase().contains(
                            query.toLowerCase(),
                          ),
                    )
                    .toList();
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Qidirish',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (value) => setState(() => query = value),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: FilterChip(
                              label: const Text('Faqat faol'),
                              selected: activeOnly,
                              onSelected: (value) =>
                                  setState(() => activeOnly = value),
                            ),
                          ),
                          if (widget.session.can(widget.kind.writePermission))
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: FilledButton.icon(
                                onPressed: opening
                                    ? null
                                    : () => open(null, entries),
                                icon: const Icon(Icons.add),
                                label: const Text('Yangi'),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('Ro‘yxat bo‘sh'))
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final row = filtered[index];
                                final parent = entries
                                    .where(
                                      (entry) => entry['id'] == row['parent'],
                                    )
                                    .firstOrNull;
                                final detail = switch (widget.kind) {
                                  MobileCashConfigKind.registers =>
                                    row['open_shift'] == null
                                        ? 'Smena yopiq'
                                        : 'Smena #${row['open_shift']} ochiq',
                                  MobileCashConfigKind.methods =>
                                    '${_paymentType(row['type'])}${row['requires_reference'] == true ? ' · Tranzaksiya raqami talab qilinadi' : ''}',
                                  MobileCashConfigKind.expenseCategories =>
                                    parent == null
                                        ? 'Ota kategoriya yo‘q'
                                        : '${parent['name']}',
                                };
                                return Card(
                                  child: ListTile(
                                    title: Text('${row['name']}'),
                                    subtitle: Text(
                                      '$detail\n${row['is_active'] == true ? 'Faol' : 'Nofaol'}',
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: opening
                                        ? null
                                        : () => open(row, entries),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
    ),
  );
}

String _paymentType(Object? type) =>
    const {'cash': 'Naqd', 'card': 'Karta', 'online': 'Onlayn'}[type] ??
    '$type';

class _CashConfigEditor extends StatefulWidget {
  const _CashConfigEditor({
    required this.session,
    required this.kind,
    required this.record,
    required this.entries,
  });
  final Cashier session;
  final MobileCashConfigKind kind;
  final Json? record;
  final List<Json> entries;

  @override
  State<_CashConfigEditor> createState() => _CashConfigEditorState();
}

class _CashConfigEditorState extends State<_CashConfigEditor> {
  late final name = TextEditingController(
    text: '${widget.record?['name'] ?? ''}',
  );
  late final serial = TextEditingController(
    text: '${widget.record?['fiscal_module_serial'] ?? ''}',
  );
  late final terminal = TextEditingController(
    text: '${widget.record?['fiscal_terminal_id'] ?? ''}',
  );
  late bool active = widget.record?['is_active'] != false;
  late bool reference = widget.record?['requires_reference'] == true;
  late String type = '${widget.record?['type'] ?? 'cash'}';
  late Object? parent = widget.record?['parent'];
  bool busy = false;
  bool uncertain = false;
  String? error;
  bool get canWrite => widget.session.can(widget.kind.writePermission);
  bool get enabled => canWrite && !busy && !uncertain;

  @override
  void dispose() {
    name.dispose();
    serial.dispose();
    terminal.dispose();
    super.dispose();
  }

  List<Json> get parents {
    final excluded = <Object?>{widget.record?['id']};
    var changed = true;
    while (changed) {
      changed = false;
      for (final row in widget.entries) {
        if (excluded.contains(row['parent']) &&
            row['parent'] != null &&
            excluded.add(row['id'])) {
          changed = true;
        }
      }
    }
    return [
      {'id': 0, 'name': 'Ota kategoriya yo‘q'},
      for (final row in widget.entries)
        if (!excluded.contains(row['id'])) row,
    ];
  }

  Future<void> save() async {
    if (!enabled) return;
    if (name.text.trim().isEmpty ||
        name.text.trim().length >
            (widget.kind == MobileCashConfigKind.expenseCategories
                ? 100
                : 50)) {
      setState(() => error = 'Nomini tekshiring.');
      return;
    }
    final body = <String, Object?>{
      'name': name.text.trim(),
      'is_active': active,
    };
    switch (widget.kind) {
      case MobileCashConfigKind.registers:
        body.addAll({
          'fiscal_module_serial': serial.text.trim(),
          'fiscal_terminal_id': terminal.text.trim(),
        });
      case MobileCashConfigKind.methods:
        body.addAll({'type': type, 'requires_reference': reference});
      case MobileCashConfigKind.expenseCategories:
        body['parent'] = parent == 0 ? null : parent;
    }
    await mutate(() async {
      final id = widget.record?['id'];
      if (id == null) {
        await widget.session.api.post(widget.kind.path, body);
      } else {
        await widget.session.api.request(
          'PATCH',
          '${widget.kind.path}$id/',
          body: body,
        );
      }
    });
  }

  Future<void> remove() async {
    if (!enabled || widget.record == null) return;
    if (!await confirm(
          context,
          '“${widget.record!['name']}” o‘chirilsinmi?',
          'O‘chirish',
        ) ||
        !mounted) {
      return;
    }
    await mutate(() async {
      await widget.session.api.request(
        'DELETE',
        '${widget.kind.path}${widget.record!['id']}/',
      );
    });
  }

  Future<void> mutate(Future<void> Function() operation) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        uncertain =
            failure is! PosError ||
            failure.status == null ||
            failure.status! >= 500;
        error = uncertain
            ? 'Server javobi kelmadi. Ro‘yxatga qaytib, saqlangan holatni tekshiring.'
            : '$failure';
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
        title: Text(
          widget.record == null ? 'Yangi yozuv' : '${widget.record!['name']}',
        ),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            input(controller: name, label: 'Nomi', enabled: enabled),
            const SizedBox(height: 16),
            if (widget.kind == MobileCashConfigKind.registers) ...[
              input(
                controller: serial,
                label: 'Fiskal modul seriya raqami',
                enabled: enabled,
              ),
              const SizedBox(height: 16),
              input(
                controller: terminal,
                label: 'Fiskal terminal ID',
                enabled: enabled,
              ),
              if (widget.record != null) ...[
                const SizedBox(height: 16),
                info('Oxirgi Z №', widget.record!['last_z_number']),
                info('Ochiq smena', widget.record!['open_shift']),
              ],
            ],
            if (widget.kind == MobileCashConfigKind.methods) ...[
              DropdownButtonFormField<String>(
                initialValue: type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Turi'),
                items: [
                  for (final value in const ['cash', 'card', 'online'])
                    DropdownMenuItem(
                      value: value,
                      child: Text(_paymentType(value)),
                    ),
                ],
                onChanged: enabled
                    ? (value) => setState(() => type = value!)
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tranzaksiya raqami talab qilinadi'),
                value: reference,
                onChanged: enabled
                    ? (value) => setState(() => reference = value)
                    : null,
              ),
            ],
            if (widget.kind == MobileCashConfigKind.expenseCategories)
              DropdownButtonFormField<Object>(
                initialValue: parents.any((row) => row['id'] == (parent ?? 0))
                    ? parent ?? 0
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ota kategoriya'),
                items: [
                  for (final row in parents)
                    DropdownMenuItem(
                      value: row['id'] as Object,
                      child: Text(
                        '${row['name']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: enabled
                    ? (value) => setState(() => parent = value)
                    : null,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Faol'),
              value: active,
              onChanged: enabled
                  ? (value) => setState(() => active = value)
                  : null,
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: alert(error!, danger: true),
              ),
            if (canWrite && widget.record != null && !uncertain)
              TextButton.icon(
                onPressed: enabled ? remove : null,
                icon: const Icon(Icons.delete_outline),
                label: const Text('O‘chirish'),
              ),
          ],
        ),
      ),
      bottomNavigationBar: canWrite
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: busy
                    ? null
                    : uncertain
                    ? () => Navigator.pop(context)
                    : save,
                child: Text(
                  uncertain
                      ? 'Ro‘yxatga qaytish'
                      : busy
                      ? 'Saqlanmoqda…'
                      : 'Saqlash',
                ),
              ),
            )
          : null,
    ),
  );
}
