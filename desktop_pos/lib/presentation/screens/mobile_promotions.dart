import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

const _promotionTypes = <String, String>{
  'percent': 'Foiz chegirma',
  'fixed_amount': 'Summa chegirma',
  'buy_x_get_y': 'N ta olsang M ta tekin',
  'receipt_threshold': 'Chek summasiga chegirma',
  'bundle': 'Komplekt narx',
};

Future<void> showMobilePromotions(BuildContext context, Cashier session) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => MobilePromotions(session: session)),
    );

class MobilePromotions extends StatefulWidget {
  const MobilePromotions({super.key, required this.session});
  final Cashier session;

  @override
  State<MobilePromotions> createState() => _MobilePromotionsState();
}

class _MobilePromotionsState extends State<MobilePromotions> {
  int page = 1;
  String search = '';
  String type = '';
  String active = '';
  bool opening = false;
  late Future<Object?> result = load();

  bool get allowed => widget.session.can('product.view');
  bool get canWrite => widget.session.can('promotion.manage');

  Future<Object?> load() async {
    if (!allowed) throw const PosError('Aksiyalar uchun ruxsat yo‘q.');
    return widget.session.api.get('promotions/', {
      'page': page,
      'page_size': 30,
      if (search.isNotEmpty) 'search': search,
      if (type.isNotEmpty) 'type': type,
      if (active.isNotEmpty) 'is_active': active,
    });
  }

  void reload({bool reset = false}) => setState(() {
    if (reset) page = 1;
    result = load();
  });

  Future<void> open(Json? row) async {
    if (opening || !allowed || row == null && !canWrite) return;
    setState(() => opening = true);
    try {
      final document = row == null
          ? null
          : map(await widget.session.api.get('promotions/${row['id']}/'));
      if (!mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              _PromotionEditor(session: widget.session, document: document),
        ),
      );
      if (mounted) reload();
    } catch (error) {
      if (mounted) toast(context, error);
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Aksiyalar'),
      actions: [
        IconButton(
          tooltip: 'Yangilash',
          onPressed: allowed && !opening ? () => reload() : null,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: !allowed
          ? const Center(child: Text('Aksiyalar uchun ruxsat yo‘q.'))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      input(
                        label: 'Aksiya nomi',
                        icon: Icons.search,
                        submit: (value) {
                          search = value.trim();
                          reload(reset: true);
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: type,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Turi'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Barcha turlar'),
                          ),
                          for (final entry in _promotionTypes.entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (value) {
                          type = value ?? '';
                          reload(reset: true);
                        },
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final option in const [
                              ('', 'Barchasi'),
                              ('true', 'Faol'),
                              ('false', 'Nofaol'),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(option.$2),
                                  selected: active == option.$1,
                                  onSelected: (_) {
                                    active = option.$1;
                                    reload(reset: true);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (opening) const LinearProgressIndicator(),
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
                                Text('${snapshot.error}'),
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
                      final next =
                          snapshot.data is Map &&
                          map(snapshot.data)['next'] != null;
                      return Column(
                        children: [
                          Expanded(
                            child: entries.isEmpty
                                ? const Center(child: Text('Aksiyalar yo‘q'))
                                : ListView.separated(
                                    itemCount: entries.length,
                                    separatorBuilder: (_, _) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final entry = entries[index];
                                      return ListTile(
                                        title: Text('${entry['name']}'),
                                        subtitle: Text(
                                          '${_promotionTypes[entry['type']] ?? entry['type']} · ${entry['is_active'] == true ? 'Faol' : 'Nofaol'}\n'
                                          '${timeText(entry['starts_at'])} — ${entry['ends_at'] == null ? 'Muddatsiz' : timeText(entry['ends_at'])}',
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                        onTap: opening
                                            ? null
                                            : () => open(entry),
                                      );
                                    },
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextButton(
                                    onPressed: page > 1 && !opening
                                        ? () {
                                            page--;
                                            reload();
                                          }
                                        : null,
                                    child: const Text('Oldingi'),
                                  ),
                                ),
                                Text('$page-sahifa'),
                                Expanded(
                                  child: TextButton(
                                    onPressed: next && !opening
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
              onPressed: opening ? null : () => open(null),
              icon: const Icon(Icons.add),
              label: const Text('Yangi aksiya'),
            ),
          )
        : null,
  );
}

class _PromotionEditor extends StatefulWidget {
  const _PromotionEditor({required this.session, this.document});
  final Cashier session;
  final Json? document;

  @override
  State<_PromotionEditor> createState() => _PromotionEditorState();
}

class _PromotionEditorState extends State<_PromotionEditor> {
  late final name = TextEditingController(
    text: '${widget.document?['name'] ?? ''}',
  );
  late final value = TextEditingController(
    text: '${widget.document?['value'] ?? '0'}',
  );
  late final buy = TextEditingController(
    text: '${widget.document?['buy_quantity'] ?? ''}',
  );
  late final free = TextEditingController(
    text: '${widget.document?['free_quantity'] ?? ''}',
  );
  late final threshold = TextEditingController(
    text: '${widget.document?['min_receipt_amount'] ?? ''}',
  );
  late final priority = TextEditingController(
    text: '${widget.document?['priority'] ?? 0}',
  );
  late String type = '${widget.document?['type'] ?? 'percent'}';
  late bool active = widget.document?['is_active'] != false;
  late DateTime starts =
      DateTime.tryParse('${widget.document?['starts_at']}')?.toLocal() ??
      DateUtils.dateOnly(DateTime.now());
  late DateTime? ends = DateTime.tryParse(
    '${widget.document?['ends_at']}',
  )?.toLocal();
  late final items = rows(
    widget.document?['items'],
  ).map((row) => <String, dynamic>{...row}).toList();
  bool busy = false;
  bool uncertain = false;
  String? error;

  bool get canWrite => widget.session.can('promotion.manage');
  bool get disabled => busy || uncertain || !canWrite;

  @override
  void dispose() {
    for (final controller in [name, value, buy, free, threshold, priority]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> date(bool start) async {
    final initial = start ? starts : ends ?? starts;
    final day = await showDatePicker(
      context: context,
      firstDate: DateTime(initial.year < 2000 ? initial.year : 2000),
      lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
      initialDate: initial,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (start) {
        starts = selected;
      } else {
        ends = selected;
      }
    });
  }

  Future<void> addItem() async {
    var kind = 'product';
    if (type != 'bundle') {
      final selected = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Tovar'),
              onTap: () => Navigator.pop(context, 'product'),
            ),
            ListTile(
              title: const Text('Kategoriya'),
              onTap: () => Navigator.pop(context, 'category'),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      kind = selected;
    }
    final target = await Navigator.of(context).push<Json>(
      MaterialPageRoute(
        builder: (_) =>
            _PromotionTargetPicker(session: widget.session, kind: kind),
      ),
    );
    if (target == null || !mounted) return;
    setState(
      () => items.add({
        kind: target['id'],
        '${kind}_name': target['name'],
        'quantity': type == 'bundle' ? '1.000' : null,
      }),
    );
  }

  Future<void> editQuantity(int index) async {
    var entered = '${items[index]['quantity'] ?? 1}';
    final result = await formDialog<String>(
      context,
      title: 'Komplektdagi miqdor',
      content: (_, saving, _) => input(
        label: 'Miqdor',
        initial: entered,
        enabled: !saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        change: (text) => entered = text,
      ),
      save: () async => _decimal(entered, quantityValue: true, positive: true),
    );
    if (result != null && mounted) {
      setState(() => items[index]['quantity'] = result);
    }
  }

  String _decimal(
    String text, {
    bool quantityValue = false,
    bool positive = false,
    bool percent = false,
  }) {
    final normalized = text.replaceAll(' ', '').replaceAll(',', '.');
    final pattern = quantityValue
        ? RegExp(r'^\d{1,11}(?:\.\d{1,3})?$')
        : RegExp(r'^\d{1,12}(?:\.\d{1,2})?$');
    final parsed = num.tryParse(normalized);
    if (!pattern.hasMatch(normalized) ||
        parsed == null ||
        !parsed.isFinite ||
        parsed < 0 ||
        positive && parsed <= 0 ||
        percent && parsed > 100) {
      throw PosError(
        quantityValue
            ? 'Musbat miqdor kiriting (aniqlik 3 xona).'
            : 'Summa yoki foiz noto‘g‘ri.',
      );
    }
    return parsed.toStringAsFixed(quantityValue ? 3 : 2);
  }

  Future<void> save() async {
    if (disabled) return;
    Json body;
    try {
      if (name.text.trim().isEmpty) {
        throw const PosError('Aksiya nomini kiriting.');
      }
      if (name.text.trim().length > 150) {
        throw const PosError('Aksiya nomi 150 belgidan oshmasin.');
      }
      if (ends != null && !ends!.isAfter(starts)) {
        throw const PosError(
          'Tugash vaqti boshlanishdan keyin bo‘lishi kerak.',
        );
      }
      final rank = int.tryParse(priority.text.trim());
      if (rank == null || rank < -2147483648 || rank > 2147483647) {
        throw const PosError('Ustuvorlik butun son bo‘lishi kerak.');
      }
      if (type != 'receipt_threshold' && items.isEmpty) {
        throw const PosError('Kamida bitta tovar yoki kategoriya tanlang.');
      }
      if (type == 'bundle' && items.any((row) => row['product'] == null)) {
        throw const PosError('Komplekt uchun faqat tovarlarni tanlang.');
      }
      body = {
        'name': name.text.trim(),
        'type': type,
        'value': type == 'buy_x_get_y'
            ? '0.00'
            : _decimal(
                value.text,
                percent: type == 'percent' || type == 'receipt_threshold',
              ),
        'buy_quantity': type == 'buy_x_get_y'
            ? _decimal(buy.text, quantityValue: true, positive: true)
            : null,
        'free_quantity': type == 'buy_x_get_y'
            ? _decimal(free.text, quantityValue: true, positive: true)
            : null,
        'min_receipt_amount': type == 'receipt_threshold'
            ? _decimal(threshold.text)
            : null,
        'starts_at': starts.toUtc().toIso8601String(),
        'ends_at': ends?.toUtc().toIso8601String(),
        'priority': rank,
        'is_active': active,
        'items': type == 'receipt_threshold'
            ? []
            : [
                for (final item in items)
                  {
                    'product': item['product'],
                    'category': item['category'],
                    'quantity': type == 'bundle'
                        ? _decimal(
                            '${item['quantity'] ?? ''}',
                            quantityValue: true,
                            positive: true,
                          )
                        : null,
                  },
              ],
      };
    } catch (problem) {
      setState(() => error = '$problem');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final id = widget.document?['id'];
      if (id == null) {
        await widget.session.api.post('promotions/', body);
      } else {
        await widget.session.api.request(
          'PATCH',
          'promotions/$id/',
          body: body,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (problem) {
      if (mounted) {
        setState(() {
          uncertain =
              problem is! PosError ||
              problem.status == null ||
              problem.status! >= 500;
          error = uncertain
              ? 'Javob kelmadi. Takroran saqlashdan oldin aksiyalar ro‘yxatini tekshiring.'
              : '$problem';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> delete() async {
    if (disabled || widget.document == null) return;
    if (!await confirm(context, 'Aksiyani o‘chirasizmi?', 'O‘chirish') ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.request(
        'DELETE',
        'promotions/${widget.document!['id']}/',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (problem) {
      if (mounted) setState(() => error = '$problem');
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
          widget.document == null ? 'Yangi aksiya' : 'Aksiya tafsilotlari',
        ),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            input(controller: name, label: 'Nomi', enabled: !disabled),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Aksiya turi'),
              items: [
                for (final entry in _promotionTypes.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: disabled
                  ? null
                  : (selected) => setState(() => type = selected!),
            ),
            const SizedBox(height: 16),
            if (type != 'buy_x_get_y')
              input(
                controller: value,
                label: switch (type) {
                  'percent' => 'Chegirma foizi, %',
                  'receipt_threshold' => 'Chek chegirmasi foizi, %',
                  'bundle' => 'Komplekt narxi, so‘m',
                  _ => 'Har bir qadoqdan chegirma, so‘m',
                },
                enabled: !disabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            if (type == 'buy_x_get_y') ...[
              input(
                controller: buy,
                label: 'N ta olsa',
                enabled: !disabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              const SizedBox(height: 16),
              input(
                controller: free,
                label: 'M ta tekin',
                enabled: !disabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ],
            if (type == 'receipt_threshold') ...[
              const SizedBox(height: 16),
              input(
                controller: threshold,
                label: 'Chek summasi kamida',
                enabled: !disabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: disabled ? null : () => date(true),
              child: Text('Boshlanish · ${timeText(starts.toIso8601String())}'),
            ),
            OutlinedButton(
              onPressed: disabled ? null : () => date(false),
              child: Text(
                'Tugash · ${ends == null ? 'Muddatsiz' : timeText(ends!.toIso8601String())}',
              ),
            ),
            if (ends != null)
              TextButton(
                onPressed: disabled ? null : () => setState(() => ends = null),
                child: const Text('Tugash vaqtini olib tashlash'),
              ),
            const SizedBox(height: 16),
            input(
              controller: priority,
              label: 'Ustuvorlik',
              enabled: !disabled,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Faol'),
              value: active,
              onChanged: disabled
                  ? null
                  : (selected) => setState(() => active = selected),
            ),
            if (type != 'receipt_threshold') ...[
              const SizedBox(height: 8),
              Text(
                type == 'bundle'
                    ? 'Komplekt tarkibi'
                    : 'Tovarlar va kategoriyalar',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (var index = 0; index < items.length; index++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${items[index]['product_name'] ?? items[index]['category_name'] ?? '#${items[index]['product'] ?? items[index]['category']}'}',
                  ),
                  subtitle: Text(
                    type == 'bundle'
                        ? '${items[index]['quantity'] ?? 'Miqdor tanlanmagan'} dona'
                        : items[index]['product'] == null
                        ? 'Kategoriya'
                        : 'Tovar',
                  ),
                  onTap: type == 'bundle' && !disabled
                      ? () => editQuantity(index)
                      : null,
                  trailing: !canWrite
                      ? null
                      : IconButton(
                          tooltip: 'Qatorni o‘chirish',
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: disabled
                              ? null
                              : () => setState(() => items.removeAt(index)),
                        ),
                ),
              if (canWrite)
                OutlinedButton.icon(
                  onPressed: disabled ? null : addItem,
                  icon: const Icon(Icons.add),
                  label: Text(
                    type == 'bundle'
                        ? 'Komplektga tovar qo‘shish'
                        : 'Tovar yoki kategoriya qo‘shish',
                  ),
                ),
            ],
            if (error != null) ...[
              const SizedBox(height: 16),
              alert(error!, danger: true),
            ],
            if (canWrite && widget.document != null)
              TextButton.icon(
                onPressed: disabled ? null : delete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Aksiyani o‘chirish'),
              ),
          ],
        ),
      ),
      bottomNavigationBar: !canWrite
          ? null
          : SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: busy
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
            ),
    ),
  );
}

class _PromotionTargetPicker extends StatefulWidget {
  const _PromotionTargetPicker({required this.session, required this.kind});
  final Cashier session;
  final String kind;

  @override
  State<_PromotionTargetPicker> createState() => _PromotionTargetPickerState();
}

class _PromotionTargetPickerState extends State<_PromotionTargetPicker> {
  String query = '';
  int page = 1;
  late Future<Object?> result = load();

  Future<Object?> load() => widget.session.api.get(
    widget.kind == 'product' ? 'products/' : 'categories/',
    {'search': query, 'page': page, 'page_size': 30},
  );

  void reload() => setState(() {
    result = load();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.kind == 'product' ? 'Tovarni tanlash' : 'Kategoriyani tanlash',
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: input(
              label: 'Qidirish',
              submit: (value) {
                query = value.trim();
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
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: OutlinedButton(
                      onPressed: reload,
                      child: const Text('Qayta urinish'),
                    ),
                  );
                }
                final entries = rows(snapshot.data);
                final next =
                    snapshot.data is Map && map(snapshot.data)['next'] != null;
                return Column(
                  children: [
                    Expanded(
                      child: entries.isEmpty
                          ? const Center(child: Text('Topilmadi'))
                          : ListView.builder(
                              itemCount: entries.length,
                              itemBuilder: (context, index) => ListTile(
                                title: Text('${entries[index]['name']}'),
                                onTap: () =>
                                    Navigator.pop(context, entries[index]),
                              ),
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: page == 1
                                  ? null
                                  : () {
                                      page--;
                                      reload();
                                    },
                              child: const Text('Oldingi'),
                            ),
                          ),
                          Text('$page-sahifa'),
                          Expanded(
                            child: TextButton(
                              onPressed: !next
                                  ? null
                                  : () {
                                      page++;
                                      reload();
                                    },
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
