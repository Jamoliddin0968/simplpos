import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileSystemKind {
  settings('Do‘kon sozlamalari', 'settings/'),
  users('Foydalanuvchilar', 'users/'),
  roles('Rollar', 'roles/');

  const MobileSystemKind(this.title, this.path);
  final String title;
  final String path;
}

Future<void> showMobileSystem(
  BuildContext context,
  Cashier session,
  MobileSystemKind kind,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileSystem(session: session, kind: kind),
  ),
);

class MobileSystem extends StatefulWidget {
  const MobileSystem({super.key, required this.session, required this.kind});
  final Cashier session;
  final MobileSystemKind kind;

  @override
  State<MobileSystem> createState() => _MobileSystemState();
}

class _MobileSystemState extends State<MobileSystem> {
  bool get allowed =>
      widget.kind == MobileSystemKind.settings ||
      widget.session.can('user.manage');
  bool get canWrite => widget.session.can(
    widget.kind == MobileSystemKind.roles ? 'role.manage' : 'user.manage',
  );
  int page = 1;
  String search = '';
  String active = '';
  late Future<Object?> result = load();

  Future<Object?> load() async {
    if (!allowed) throw const PosError('Ushbu bo‘limga ruxsatingiz yo‘q.');
    return widget.session.api.get(widget.kind.path, {
      'page': page,
      'page_size': 30,
      if (widget.kind == MobileSystemKind.users) ...{
        'search': search,
        if (active.isNotEmpty) 'is_active': active,
      },
    });
  }

  void reload() => setState(() {
    result = load();
  });

  Future<void> edit(Json? record) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _SystemEditor(
          session: widget.session,
          kind: widget.kind,
          record: record,
        ),
      ),
    );
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == MobileSystemKind.settings) {
      return _SystemEditor(session: widget.session, kind: widget.kind);
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind.title)),
      body: SafeArea(
        child: !allowed
            ? const Center(child: Text('Ushbu bo‘limga ruxsatingiz yo‘q.'))
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Qidirish',
                        prefixIcon: Icon(Icons.search),
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (value) {
                        search = value.trim();
                        page = 1;
                        reload();
                      },
                    ),
                  ),
                  if (widget.kind == MobileSystemKind.users)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: DropdownButtonFormField<String>(
                        initialValue: active,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Holati'),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('Barchasi')),
                          DropdownMenuItem(value: 'true', child: Text('Faol')),
                          DropdownMenuItem(
                            value: 'false',
                            child: Text('Nofaol'),
                          ),
                        ],
                        onChanged: (value) {
                          active = value ?? '';
                          page = 1;
                          reload();
                        },
                      ),
                    ),
                  Expanded(
                    child: FutureBuilder<Object?>(
                      future: result,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError) {
                          return _retry(snapshot.error, reload);
                        }
                        final all = rows(snapshot.data);
                        final records = widget.kind == MobileSystemKind.roles
                            ? all
                                  .where(
                                    (row) => '${row['name']}'
                                        .toLowerCase()
                                        .contains(search.toLowerCase()),
                                  )
                                  .toList()
                            : all;
                        return Column(
                          children: [
                            Expanded(
                              child: records.isEmpty
                                  ? const Center(child: Text('Ro‘yxat bo‘sh'))
                                  : ListView.separated(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      itemCount: records.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 1),
                                      itemBuilder: (context, index) {
                                        final row = records[index];
                                        return ListTile(
                                          title: Text(
                                            '${row[widget.kind == MobileSystemKind.users ? 'username' : 'name']}',
                                          ),
                                          subtitle: Text(
                                            widget.kind ==
                                                    MobileSystemKind.users
                                                ? '${row['full_name'] ?? ''}\n${row['is_active'] == true ? 'Faol' : 'Nofaol'} · ${row['role_name'] ?? 'Rol yo‘q'}'
                                                : '${row['users_count'] ?? 0} xodim · ${row['max_discount_percent']}% chegirma',
                                          ),
                                          isThreeLine:
                                              widget.kind ==
                                              MobileSystemKind.users,
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => edit(row),
                                        );
                                      },
                                    ),
                            ),
                            if (widget.kind == MobileSystemKind.users)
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
                                      child: Text('$page'),
                                    ),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed:
                                            map(snapshot.data)['next'] != null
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
      bottomNavigationBar: allowed && canWrite
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: () => edit(null),
                icon: const Icon(Icons.add),
                label: const Text('Yangi'),
              ),
            )
          : null,
    );
  }
}

Widget _retry(Object? error, VoidCallback retry) => Center(
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$error', textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: retry, child: const Text('Qayta urinish')),
      ],
    ),
  ),
);

class _SystemEditor extends StatefulWidget {
  const _SystemEditor({required this.session, required this.kind, this.record});
  final Cashier session;
  final MobileSystemKind kind;
  final Json? record;

  @override
  State<_SystemEditor> createState() => _SystemEditorState();
}

class _SystemEditorState extends State<_SystemEditor> {
  static const storeFields = <String, String>{
    'name': 'Do‘kon nomi',
    'legal_name': 'Yuridik nomi',
    'inn': 'STIR',
    'phone': 'Telefon',
    'address': 'Manzil',
    'receipt_header': 'Chek boshidagi matn',
    'receipt_footer': 'Chek oxiridagi matn',
    'expiry_warning_days': 'Muddat yaqinligi (kun)',
    'debt_reminder_days_before': 'Qarzdan oldin eslatma (kun)',
    'overdue_reminder_interval_days': 'Kechikkan qarz eslatmasi oralig‘i (kun)',
  };
  final fields = <String, TextEditingController>{};
  Set<String> selectedPermissions = {};
  List<Json> references = [];
  Json source = {};
  Object? role;
  bool flag = true;
  bool busy = false;
  bool loaded = false;
  String? error;
  String permissionSearch = '';
  late Future<void> initialization = initialize();

  bool get settings => widget.kind == MobileSystemKind.settings;
  bool get users => widget.kind == MobileSystemKind.users;
  bool get allowed => settings || widget.session.can('user.manage');
  bool get editable => widget.session.can(
    settings
        ? 'settings.manage'
        : users
        ? 'user.manage'
        : 'role.manage',
  );

  Future<void> initialize() async {
    if (!allowed) throw const PosError('Ushbu bo‘limga ruxsatingiz yo‘q.');
    source = settings
        ? map(await widget.session.api.get('settings/'))
        : widget.record == null
        ? {}
        : map(
            await widget.session.api.get(
              '${widget.kind.path}${widget.record!['id']}/',
            ),
          );
    if (users) {
      references = await widget.session.api.list('roles/');
      role = source['role'];
      flag = source['is_active'] != false;
    } else if (!settings) {
      references = editable
          ? await widget.session.api.list('permissions/')
          : [];
      selectedPermissions = (source['permissions'] as List? ?? [])
          .map((code) => '$code')
          .toSet();
    } else {
      flag = source['is_vat_payer'] == true;
    }
    if (!mounted) return;
    final names = settings
        ? storeFields.keys
        : users
        ? ['username', 'full_name', 'phone', 'password', 'pin']
        : ['name', 'max_discount_percent'];
    for (final controller in fields.values) {
      controller.dispose();
    }
    fields.clear();
    for (final name in names) {
      fields[name] = TextEditingController(
        text: '${source[name] ?? (name == 'max_discount_percent' ? '0' : '')}',
      );
    }
    setState(() => loaded = true);
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String value(String key) => fields[key]!.text.trim();

  Future<void> save() async {
    if (busy || !editable || !loaded) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = <String, dynamic>{};
      if (settings) {
        for (final entry in storeFields.entries) {
          if (entry.key.endsWith('_days') ||
              entry.key == 'debt_reminder_days_before') {
            final parsed = int.tryParse(value(entry.key));
            if (parsed == null ||
                parsed < 0 ||
                entry.key == 'overdue_reminder_interval_days' && parsed < 1) {
              throw PosError('${entry.value} qiymatini to‘g‘ri kiriting.');
            }
            body[entry.key] = parsed;
          } else {
            body[entry.key] = value(entry.key);
          }
        }
        if (body['name'] == '') throw const PosError('Do‘kon nomini kiriting.');
        body['is_vat_payer'] = flag;
      } else if (users) {
        if (value('username').isEmpty) {
          throw const PosError('Loginni kiriting.');
        }
        final password = fields['password']!.text;
        final pin = fields['pin']!.text;
        if ((source.isEmpty || password.isNotEmpty) && password.length < 6) {
          throw const PosError('Parol kamida 6 belgidan iborat bo‘lsin.');
        }
        if (pin.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(pin)) {
          throw const PosError('PIN 4–8 raqamdan iborat bo‘lsin.');
        }
        body.addAll({
          'username': value('username'),
          'full_name': value('full_name'),
          'phone': value('phone'),
          'role': role,
          'is_active': flag,
          if (password.isNotEmpty) 'password': password,
          if (pin.isNotEmpty) 'pin': pin,
        });
      } else {
        final discount = num.tryParse(
          value('max_discount_percent').replaceAll(',', '.'),
        );
        if (value('name').isEmpty ||
            discount == null ||
            !discount.isFinite ||
            discount < 0 ||
            discount > 100) {
          throw const PosError(
            'Rol nomi va 0–100 oralig‘idagi chegirmani kiriting.',
          );
        }
        if (widget.session.user?['is_superuser'] != true &&
            discount > number(widget.session.user?['max_discount_percent'])) {
          throw const PosError(
            'Chegirma chegarasi sizning ruxsatingizdan oshmasin.',
          );
        }
        body.addAll({
          'name': value('name'),
          'max_discount_percent': decimal(minor(discount)),
          'permissions': selectedPermissions.toList()..sort(),
        });
      }
      final saved = settings
          ? map(
              await widget.session.api.request(
                'PATCH',
                'settings/',
                body: body,
              ),
            )
          : source.isEmpty
          ? await widget.session.api.post(widget.kind.path, body)
          : map(
              await widget.session.api.request(
                'PATCH',
                '${widget.kind.path}${source['id']}/',
                body: body,
              ),
            );
      if (!mounted) return;
      if (settings) {
        widget.session.store = saved;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Sozlamalar saqlandi')));
      } else {
        Navigator.pop(context, true);
      }
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteRole() async {
    if (busy ||
        !editable ||
        users ||
        settings ||
        source.isEmpty ||
        source['is_system'] == true) {
      return;
    }
    if (!await confirm(
          context,
          '“${source['name']}” rolini o‘chirasizmi?',
          'O‘chirish',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.request('DELETE', 'roles/${source['id']}/');
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) setState(() => error = '$failure');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    String name,
    String label, {
    bool secret = false,
    bool numeric = false,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: input(
      controller: fields[name],
      label: label,
      secret: secret,
      enabled: editable && !busy,
      lines: lines,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
    ),
  );

  Widget permissionList() {
    final actor = (widget.session.user?['permissions'] as List? ?? [])
        .map((code) => '$code')
        .toSet();
    final superuser = widget.session.user?['is_superuser'] == true;
    final options = references.where(
      (permission) =>
          '${permission['name']} ${permission['code']} ${permission['group']}'
              .toLowerCase()
              .contains(permissionSearch.toLowerCase()),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Ruxsatlar', style: TextStyle(fontWeight: FontWeight.w700)),
        if (!editable) ...[
          for (final code in selectedPermissions) ListTile(title: Text(code)),
        ] else ...[
          TextField(
            decoration: const InputDecoration(labelText: 'Ruxsat qidirish'),
            onChanged: (value) => setState(() => permissionSearch = value),
          ),
          for (final permission in options)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${permission['name']}'),
              subtitle: Text('${permission['group']}'),
              value: selectedPermissions.contains(permission['code']),
              onChanged:
                  busy || !superuser && !actor.contains(permission['code'])
                  ? null
                  : (checked) => setState(() {
                      if (checked == true) {
                        selectedPermissions.add('${permission['code']}');
                      } else {
                        selectedPermissions.remove('${permission['code']}');
                      }
                    }),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.kind.title),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: FutureBuilder<void>(
          future: initialization,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _retry(
                snapshot.error,
                () => setState(() {
                  initialization = initialize();
                }),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!editable)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text('Faqat ko‘rish'),
                  ),
                if (settings) ...[
                  for (final entry in storeFields.entries)
                    field(
                      entry.key,
                      entry.value,
                      numeric: entry.key.contains('days'),
                      lines: entry.key.startsWith('receipt_') ? 3 : 1,
                    ),
                  SwitchListTile(
                    title: const Text('QQS to‘lovchisi'),
                    value: flag,
                    onChanged: editable && !busy
                        ? (value) => setState(() => flag = value)
                        : null,
                  ),
                ] else if (users) ...[
                  field('username', 'Login'),
                  field('full_name', 'F.I.Sh.'),
                  field('phone', 'Telefon'),
                  DropdownButtonFormField<Object>(
                    initialValue: references.any((item) => item['id'] == role)
                        ? role
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Rol'),
                    items: [
                      const DropdownMenuItem(value: 0, child: Text('Rol yo‘q')),
                      for (final item in references)
                        DropdownMenuItem(
                          value: item['id'],
                          child: Text('${item['name']}'),
                        ),
                    ],
                    onChanged: editable && !busy
                        ? (value) =>
                              setState(() => role = value == 0 ? null : value)
                        : null,
                  ),
                  const SizedBox(height: 16),
                  field(
                    'password',
                    source.isEmpty
                        ? 'Parol'
                        : 'Yangi parol · bo‘sh qolsa o‘zgarmaydi',
                    secret: true,
                  ),
                  field(
                    'pin',
                    'Yangi PIN · 4–8 raqam',
                    secret: true,
                    numeric: true,
                  ),
                  SwitchListTile(
                    title: const Text('Faol'),
                    value: flag,
                    onChanged: editable && !busy
                        ? (value) => setState(() => flag = value)
                        : null,
                  ),
                ] else ...[
                  field('name', 'Rol nomi'),
                  field(
                    'max_discount_percent',
                    'Maksimal chegirma, %',
                    numeric: true,
                  ),
                  if (source['is_system'] == true)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text('Tizim roli'),
                    ),
                  permissionList(),
                  if (editable &&
                      source.isNotEmpty &&
                      source['is_system'] != true)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: busy ? null : deleteRole,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Rolni o‘chirish'),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: !editable
          ? null
          : SafeArea(
              minimum: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null) alert(error!, danger: true),
                  FilledButton(
                    onPressed: busy || !loaded ? null : save,
                    child: Text(busy ? 'Saqlanmoqda…' : 'Saqlash'),
                  ),
                ],
              ),
            ),
    ),
  );
}
