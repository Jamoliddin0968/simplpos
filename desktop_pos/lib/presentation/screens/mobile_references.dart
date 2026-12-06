import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileReferenceKind {
  categories('Kategoriyalar', 'categories/', 'category.manage'),
  units('O‘lchov birliklari', 'units/', 'category.manage'),
  priceTypes('Narx turlari', 'price-types/', 'category.manage'),
  scaleFormats(
    'Tarozi shtrix-kod formatlari',
    'scale-formats/',
    'settings.manage',
  );

  const MobileReferenceKind(this.title, this.path, this.writePermission);
  final String title;
  final String path;
  final String writePermission;
}

Future<void> showMobileReferences(
  BuildContext context,
  Cashier session,
  MobileReferenceKind kind,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => MobileReferences(session: session, kind: kind),
  ),
);

class MobileReferences extends StatefulWidget {
  const MobileReferences({
    super.key,
    required this.session,
    required this.kind,
  });
  final Cashier session;
  final MobileReferenceKind kind;

  @override
  State<MobileReferences> createState() => _MobileReferencesState();
}

class _MobileReferencesState extends State<MobileReferences> {
  late Future<List<Json>> result = load();
  String query = '';
  String active = '';
  bool get allowed => widget.session.can('product.view');
  bool get editable => widget.session.can(widget.kind.writePermission);
  bool get hasActive => const {
    MobileReferenceKind.categories,
    MobileReferenceKind.scaleFormats,
  }.contains(widget.kind);

  Future<List<Json>> load() async {
    if (!allowed) throw const PosError('Ushbu bo‘limga ruxsatingiz yo‘q.');
    return widget.session.api.list(widget.kind.path);
  }

  void reload() => setState(() {
    result = load();
  });

  Future<void> open(Json? record) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ReferenceEditor(
          session: widget.session,
          kind: widget.kind,
          record: record,
        ),
      ),
    );
    if (mounted) reload();
  }

  String description(Json row) => switch (widget.kind) {
    MobileReferenceKind.categories => [
      if (row['parent_name'] != null) '${row['parent_name']}',
      row['is_active'] == true ? 'Faol' : 'Nofaol',
    ].join(' · '),
    MobileReferenceKind.units =>
      '${row['short_name']} · ${row['allow_fraction'] == true ? 'Kasr miqdor' : 'Butun miqdor'}',
    MobileReferenceKind.priceTypes =>
      row['is_default'] == true ? 'Standart narx turi' : 'Qo‘shimcha narx turi',
    MobileReferenceKind.scaleFormats =>
      '${row['value_type'] == 'price' ? 'Summa' : 'Og‘irlik'} · PLU ${row['plu_length']} · ${row['is_active'] == true ? 'Faol' : 'Nofaol'}',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.kind.title),
      actions: [
        if (allowed)
          IconButton(
            onPressed: reload,
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: !allowed
        ? const Center(child: Text('Ushbu bo‘limga ruxsatingiz yo‘q.'))
        : SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: 'Qidirish',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setState(() => query = value.trim().toLowerCase()),
                  ),
                ),
                if (hasActive)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: DropdownButtonFormField<String>(
                      initialValue: active,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Holati'),
                      items: const [
                        DropdownMenuItem(value: '', child: Text('Barchasi')),
                        DropdownMenuItem(value: 'true', child: Text('Faol')),
                        DropdownMenuItem(value: 'false', child: Text('Nofaol')),
                      ],
                      onChanged: (value) =>
                          setState(() => active = value ?? ''),
                    ),
                  ),
                Expanded(
                  child: FutureBuilder<List<Json>>(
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
                                OutlinedButton(
                                  onPressed: reload,
                                  child: const Text('Qayta urinish'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final records = snapshot.data!.where((row) {
                        final matches =
                            '${row['name'] ?? ''} ${row['prefix'] ?? ''} ${row['short_name'] ?? ''}'
                                .toLowerCase()
                                .contains(query);
                        return matches &&
                            (active.isEmpty ||
                                row['is_active'] == (active == 'true'));
                      }).toList();
                      if (records.isEmpty) {
                        return const Center(child: Text('Ro‘yxat bo‘sh'));
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        itemCount: records.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final row = records[index];
                          return ListTile(
                            title: Text('${row['name'] ?? row['prefix']}'),
                            subtitle: Text(description(row)),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => open(row),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
    bottomNavigationBar: allowed && editable
        ? SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: () => open(null),
              icon: const Icon(Icons.add),
              label: const Text('Yangi'),
            ),
          )
        : null,
  );
}

class _ReferenceEditor extends StatefulWidget {
  const _ReferenceEditor({
    required this.session,
    required this.kind,
    this.record,
  });
  final Cashier session;
  final MobileReferenceKind kind;
  final Json? record;

  @override
  State<_ReferenceEditor> createState() => _ReferenceEditorState();
}

class _ReferenceEditorState extends State<_ReferenceEditor> {
  final fields = <String, TextEditingController>{};
  List<Json> categories = [];
  Object? parent;
  String valueType = 'weight';
  bool flag = true;
  bool busy = false;
  bool uncertain = false;
  bool loaded = false;
  String? error;
  late Future<void> initialization = initialize();
  bool get editable => widget.session.can(widget.kind.writePermission);
  bool get allowed => widget.session.can('product.view');
  String get path => '${widget.kind.path}${widget.record?['id']}/';

  Future<void> initialize() async {
    await Future<void>.value();
    if (!allowed) throw const PosError('Ushbu bo‘limga ruxsatingiz yo‘q.');
    final source = widget.record == null
        ? <String, dynamic>{}
        : map(await widget.session.api.get(path));
    if (widget.kind == MobileReferenceKind.categories) {
      categories = await widget.session.api.list('categories/');
      final excluded = <Object?>{source['id']};
      var previousSize = -1;
      while (previousSize != excluded.length) {
        previousSize = excluded.length;
        excluded.addAll(
          categories
              .where(
                (row) =>
                    row['parent'] != null && excluded.contains(row['parent']),
              )
              .map((row) => row['id']),
        );
      }
      categories = categories
          .where((row) => !excluded.contains(row['id']))
          .toList();
      parent = source['parent'];
    }
    if (!mounted) return;
    final names = widget.kind == MobileReferenceKind.scaleFormats
        ? ['prefix', 'plu_length', 'value_length', 'divisor']
        : widget.kind == MobileReferenceKind.units
        ? ['name', 'short_name']
        : ['name'];
    const defaults = {'plu_length': 5, 'value_length': 5, 'divisor': 1000};
    for (final controller in fields.values) {
      controller.dispose();
    }
    fields.clear();
    for (final name in names) {
      fields[name] = TextEditingController(
        text: '${source[name] ?? defaults[name] ?? ''}',
      );
    }
    flag = switch (widget.kind) {
      MobileReferenceKind.units => source['allow_fraction'] == true,
      MobileReferenceKind.priceTypes => source['is_default'] == true,
      _ => source['is_active'] != false,
    };
    valueType = '${source['value_type'] ?? 'weight'}';
    setState(() => loaded = true);
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Json body() {
    final values = <String, dynamic>{
      for (final entry in fields.entries) entry.key: entry.value.text.trim(),
    };
    if (widget.kind != MobileReferenceKind.scaleFormats) {
      final limit = switch (widget.kind) {
        MobileReferenceKind.categories => 100,
        MobileReferenceKind.units => 30,
        _ => 50,
      };
      if (values['name'].isEmpty || values['name'].length > limit) {
        throw PosError('Nomi 1–$limit belgi bo‘lishi kerak.');
      }
    }
    switch (widget.kind) {
      case MobileReferenceKind.categories:
        if (parent != null &&
            parent != 0 &&
            !categories.any((row) => row['id'] == parent)) {
          throw const PosError('Boshqa ota kategoriyani tanlang.');
        }
        return {
          ...values,
          'parent': parent == 0 ? null : parent,
          'is_active': flag,
        };
      case MobileReferenceKind.units:
        if (values['short_name'].isEmpty || values['short_name'].length > 10) {
          throw const PosError('Qisqa nomi 1–10 belgi bo‘lishi kerak.');
        }
        return {...values, 'allow_fraction': flag};
      case MobileReferenceKind.priceTypes:
        return {...values, 'is_default': flag};
      case MobileReferenceKind.scaleFormats:
        if (!RegExp(r'^\d{1,3}$').hasMatch(values['prefix'])) {
          throw const PosError('Prefiks 1–3 raqamdan iborat bo‘lishi kerak.');
        }
        for (final name in ['plu_length', 'value_length', 'divisor']) {
          final value = int.tryParse(values[name]);
          final max = name == 'divisor' ? 2147483647 : 10;
          if (value == null || value < 1 || value > max) {
            throw PosError(
              '${name == 'divisor' ? 'Bo‘luvchi' : 'Uzunlik'} 1–$max oralig‘ida bo‘lishi kerak.',
            );
          }
          values[name] = value;
        }
        return {...values, 'value_type': valueType, 'is_active': flag};
    }
  }

  Future<void> save() async {
    if (busy || !editable || !loaded || uncertain) return;
    setState(() {
      busy = true;
      error = null;
    });
    var submitted = false;
    try {
      final data = body();
      submitted = true;
      if (widget.record == null) {
        await widget.session.api.post(widget.kind.path, data);
      } else {
        await widget.session.api.request('PATCH', path, body: data);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        uncertain =
            submitted &&
            widget.record == null &&
            (e is! PosError || e.status == null || e.status! >= 500);
        error = uncertain
            ? 'Saqlash javobi kelmadi. Takrorlashdan oldin ro‘yxatni tekshiring.'
            : '$e';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove() async {
    if (busy || !editable || widget.record == null) return;
    if (!await confirm(context, 'Yozuvni o‘chirasizmi?', 'O‘chirish') ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.request('DELETE', path);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String name, String label, {bool number = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: input(
      label: label,
      controller: fields[name],
      enabled: editable && !busy && !uncertain,
      keyboardType: number ? TextInputType.number : null,
    ),
  );

  Widget controls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.kind == MobileReferenceKind.scaleFormats) ...[
        field('prefix', 'Prefiks', number: true),
        field('plu_length', 'PLU uzunligi', number: true),
        field('value_length', 'Qiymat uzunligi', number: true),
        field('divisor', 'Bo‘luvchi', number: true),
        DropdownButtonFormField<String>(
          initialValue: valueType,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Qiymat turi'),
          items: const [
            DropdownMenuItem(value: 'weight', child: Text('Og‘irlik')),
            DropdownMenuItem(value: 'price', child: Text('Summa')),
          ],
          onChanged: editable && !busy && !uncertain
              ? (value) => valueType = value ?? 'weight'
              : null,
        ),
      ] else ...[
        field('name', 'Nomi'),
        if (widget.kind == MobileReferenceKind.units)
          field('short_name', 'Qisqa nomi'),
        if (widget.kind == MobileReferenceKind.categories)
          AbsorbPointer(
            absorbing: !editable || busy || uncertain,
            child: select(
              [
                {'id': 0, 'name': 'Yuqori daraja'},
                ...categories,
              ],
              parent ?? 0,
              (value) => parent = value,
              label: 'Ota kategoriya',
            ),
          ),
      ],
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(switch (widget.kind) {
          MobileReferenceKind.units => 'Kasr miqdorga ruxsat',
          MobileReferenceKind.priceTypes => 'Standart narx turi',
          _ => 'Faol',
        }),
        subtitle: widget.kind == MobileReferenceKind.priceTypes
            ? const Text(
                'Mijoz uchun boshqa narx turi tanlanmaganda shu narx ishlatiladi.',
              )
            : null,
        value: flag,
        onChanged: editable && !busy && !uncertain
            ? (value) => setState(() => flag = value)
            : null,
      ),
      if (error != null) alert(error!, danger: true),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.record == null
              ? 'Yangi · ${widget.kind.title}'
              : widget.kind.title,
        ),
        automaticallyImplyLeading: !busy,
        actions: [
          if (loaded && editable && widget.record != null)
            IconButton(
              onPressed: busy ? null : remove,
              tooltip: 'O‘chirish',
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<void>(
          future: initialization,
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
                      OutlinedButton(
                        onPressed: () => setState(() {
                          initialization = initialize();
                        }),
                        child: const Text('Qayta urinish'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [controls()],
            );
          },
        ),
      ),
      bottomNavigationBar: allowed && editable
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: busy || !loaded
                    ? null
                    : uncertain
                    ? () => Navigator.pop(context)
                    : save,
                child: Text(
                  uncertain
                      ? 'Ro‘yxatni tekshirish'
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
