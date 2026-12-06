import 'package:flutter/material.dart';

import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

enum MobileCashJournalKind {
  operations('Kassa amaliyotlari', 'cash-operations/'),
  expenses('Xarajatlar', 'expenses/');

  const MobileCashJournalKind(this.title, this.path);
  final String title;
  final String path;
}

Future<void> showMobileCashJournal(
  BuildContext context,
  Cashier session,
  MobileCashJournalKind kind,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => MobileCashJournal(session: session, kind: kind),
  ),
);

class MobileCashJournal extends StatefulWidget {
  const MobileCashJournal({
    super.key,
    required this.session,
    required this.kind,
  });
  final Cashier session;
  final MobileCashJournalKind kind;

  @override
  State<MobileCashJournal> createState() => _MobileCashJournalState();
}

class _MobileCashJournalState extends State<MobileCashJournal> {
  final search = TextEditingController();
  int page = 1;
  Json filters = {};
  late Future<Object?> result = load();
  bool busy = false;
  bool get expenses => widget.kind == MobileCashJournalKind.expenses;
  bool get canRead =>
      widget.session.can(expenses ? 'expense.manage' : 'cash.operation');
  bool get canCreate =>
      widget.session.can(expenses ? 'expense.create' : 'cash.operation');

  Future<Object?> load() async {
    if (!canRead) return null;
    return widget.session.api.get(widget.kind.path, {
      ...filters,
      if (expenses) 'search': search.text.trim(),
      'page': page,
      'page_size': 30,
    });
  }

  void reload({bool reset = false}) => setState(() {
    if (reset) page = 1;
    result = load();
  });

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> filter() async {
    var shift = '${filters['shift'] ?? ''}';
    var category = '${filters['category'] ?? ''}';
    Object? type = filters['type'] ?? '';
    Object? status = filters['status'] ?? '';
    DateTimeRange? dates;
    if (filters['expense_date__gte'] case final String start) {
      dates = DateTimeRange(
        start: DateTime.parse(start),
        end: DateTime.parse(filters['expense_date__lte'] as String),
      );
    }
    final selected = await formDialog<Json>(
      context,
      title: 'Filtrlar',
      submitLabel: 'Qo‘llash',
      content: (update, saving, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          input(
            label: 'Smena ID',
            initial: shift,
            enabled: !saving,
            keyboardType: TextInputType.number,
            change: (value) => shift = value,
          ),
          const SizedBox(height: 12),
          if (expenses) ...[
            input(
              label: 'Kategoriya ID',
              initial: category,
              enabled: !saving,
              keyboardType: TextInputType.number,
              change: (value) => category = value,
            ),
            const SizedBox(height: 12),
            select(
              const [
                {'id': '', 'name': 'Barcha holatlar'},
                {'id': 'active', 'name': 'Faol'},
                {'id': 'cancelled', 'name': 'Bekor qilingan'},
              ],
              status,
              (value) => status = value,
              label: 'Holati',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final picked = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                        initialDateRange: dates,
                      );
                      if (picked == null || !mounted) return;
                      dates = picked;
                      update();
                    },
              icon: const Icon(Icons.date_range),
              label: Text(
                dates == null
                    ? 'Davrni tanlash'
                    : '${isoDate(dates!.start)} — ${isoDate(dates!.end)}',
              ),
            ),
            if (dates != null)
              TextButton(
                onPressed: () {
                  dates = null;
                  update();
                },
                child: const Text('Davrni tozalash'),
              ),
          ] else
            select(
              const [
                {'id': '', 'name': 'Barcha amaliyotlar'},
                {'id': 'in', 'name': 'Kassaga kirim'},
                {'id': 'out', 'name': 'Kassadan chiqim'},
              ],
              type,
              (value) => type = value,
              label: 'Turi',
            ),
        ],
      ),
      save: () async {
        for (final value in [shift, category]) {
          if (value.trim().isNotEmpty &&
              (int.tryParse(value.trim()) ?? 0) < 1) {
            throw const PosError('ID musbat butun son bo‘lishi kerak.');
          }
        }
        return {
          if (shift.trim().isNotEmpty) 'shift': shift.trim(),
          if (expenses && category.trim().isNotEmpty)
            'category': category.trim(),
          if (!expenses && type != '') 'type': type,
          if (expenses && status != '') 'status': status,
          if (expenses && dates != null) ...{
            'expense_date__gte': isoDate(dates!.start),
            'expense_date__lte': isoDate(dates!.end),
          },
        };
      },
    );
    if (!mounted || selected == null) return;
    filters = selected;
    reload(reset: true);
  }

  Future<void> create() async {
    if (busy || !canCreate) return;
    setState(() => busy = true);
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _CashEntryEditor(session: widget.session, kind: widget.kind),
      ),
    );
    if (mounted) {
      setState(() => busy = false);
      reload(reset: true);
    }
  }

  Future<void> detail(Json row) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final value = expenses
          ? map(
              await widget.session.api.get('${widget.kind.path}${row['id']}/'),
            )
          : row;
      if (!mounted) return;
      final cancel = await showDialog<bool>(
        context: context,
        builder: (dialog) => WorkDialog(
          title: Text(expenses ? 'Xarajat tafsilotlari' : 'Kassa amaliyoti'),
          content: modalBody(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                info('Summa', '${money(value['amount'])} so‘m', strong: true),
                info(
                  'Smena',
                  value['shift'] == null ? 'Smenasiz' : '#${value['shift']}',
                ),
                if (expenses) ...[
                  info('Kategoriya', value['category_name']),
                  info('To‘lov usuli', value['payment_method_name']),
                  info('Sana', value['expense_date']),
                  info('Holati', statusName(value['status'])),
                  info('Tavsif', value['description']),
                  info('Xodim', value['created_by_name']),
                ] else ...[
                  info(
                    'Turi',
                    value['type'] == 'in' ? 'Kassaga kirim' : 'Kassadan chiqim',
                  ),
                  info('Sabab', value['reason']),
                  info('Xodim', value['user_name']),
                ],
                info('Yozilgan', timeText(value['created_at'])),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Yopish'),
            ),
            if (expenses &&
                value['status'] == 'active' &&
                widget.session.can('expense.manage'))
              OutlinedButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Xarajatni bekor qilish'),
              ),
          ],
        ),
      );
      if (cancel == true &&
          mounted &&
          await confirm(
            context,
            'Xarajatni bekor qilasizmi?',
            'Bekor qilish',
          )) {
        try {
          await widget.session.api.post(
            '${widget.kind.path}${row['id']}/cancel/',
            {},
          );
        } catch (error) {
          if (mounted) toast(context, error);
        }
      }
    } catch (error) {
      if (mounted) toast(context, error);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.kind.title),
      actions: [
        if (canRead)
          IconButton(
            onPressed: busy ? null : () => reload(),
            tooltip: 'Yangilash',
            icon: const Icon(Icons.refresh),
          ),
        if (canRead)
          IconButton(
            onPressed: busy ? null : filter,
            tooltip: 'Filtrlar',
            icon: Badge(
              isLabelVisible: filters.isNotEmpty,
              child: const Icon(Icons.filter_list),
            ),
          ),
      ],
    ),
    body: SafeArea(
      child: !canRead
          ? Center(
              child: Text(
                canCreate
                    ? 'Xarajat yaratishingiz mumkin. Ro‘yxat uchun ruxsat kerak.'
                    : 'Bu bo‘lim uchun ruxsat yo‘q.',
              ),
            )
          : Column(
              children: [
                if (expenses)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: search,
                      decoration: InputDecoration(
                        labelText: 'Tavsif bo‘yicha qidirish',
                        suffixIcon: IconButton(
                          tooltip: 'Qidirish',
                          icon: const Icon(Icons.search),
                          onPressed: () => reload(reset: true),
                        ),
                      ),
                      onSubmitted: (_) => reload(reset: true),
                    ),
                  ),
                if (filters.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      filters = {};
                      reload(reset: true);
                    },
                    child: const Text('Filtrlarni tozalash'),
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
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text('${snapshot.error}'),
                              ),
                              OutlinedButton(
                                onPressed: () => reload(),
                                child: const Text('Qayta urinish'),
                              ),
                            ],
                          ),
                        );
                      }
                      final data = map(snapshot.data);
                      final entries = rows(snapshot.data);
                      return Column(
                        children: [
                          Expanded(
                            child: entries.isEmpty
                                ? const Center(child: Text('Amaliyotlar yo‘q'))
                                : ListView.separated(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    itemCount: entries.length,
                                    separatorBuilder: (_, _) =>
                                        const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final row = entries[index];
                                      return ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          '${money(row['amount'])} so‘m',
                                        ),
                                        subtitle: Text(
                                          expenses
                                              ? '${row['category_name']} · ${statusName(row['status'])}\n${row['expense_date']} · ${row['description'] ?? ''}'
                                              : '${row['type'] == 'in' ? 'Kirim' : 'Chiqim'} · Smena #${row['shift']}\n${row['reason']}',
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                        onTap: busy ? null : () => detail(row),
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
                                    onPressed: data['next'] != null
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
    bottomNavigationBar: canCreate
        ? SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: busy ? null : create,
              icon: const Icon(Icons.add),
              label: Text(expenses ? 'Xarajat yozish' : 'Yangi amaliyot'),
            ),
          )
        : null,
  );
}

class _CashEntryEditor extends StatefulWidget {
  const _CashEntryEditor({required this.session, required this.kind});
  final Cashier session;
  final MobileCashJournalKind kind;

  @override
  State<_CashEntryEditor> createState() => _CashEntryEditorState();
}

class _CashEntryEditorState extends State<_CashEntryEditor> {
  final amount = TextEditingController();
  final description = TextEditingController();
  late final shiftField = TextEditingController(
    text: widget.session.active ? '${widget.session.shiftId}' : '',
  );
  late Future<List<List<Json>>> lookups = load();
  Object? category, method;
  String direction = 'in';
  DateTime date = DateTime.now();
  bool busy = false;
  bool uncertain = false;
  String? error;
  bool get expenses => widget.kind == MobileCashJournalKind.expenses;
  bool get permitted =>
      widget.session.can(expenses ? 'expense.create' : 'cash.operation');

  Future<List<List<Json>>> load() async {
    if (!permitted) return [];
    return Future.wait([
      if (expenses) widget.session.api.list('expense-categories/'),
      if (expenses) widget.session.api.list('payment-methods/'),
      if (widget.session.can('report.cashier'))
        widget.session.api.list('shifts/', {'status': 'open'}),
    ]);
  }

  @override
  void dispose() {
    amount.dispose();
    description.dispose();
    shiftField.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || uncertain || !permitted) return;
    final value = num.tryParse(
      amount.text.replaceAll(' ', '').replaceAll(',', '.'),
    );
    final shift = shiftField.text.trim().isEmpty
        ? null
        : int.tryParse(shiftField.text.trim());
    if (value == null ||
        !value.isFinite ||
        value > 999999999999.99 ||
        minor(value) <= 0) {
      setState(() => error = 'Musbat to‘lov summasini kiriting.');
      return;
    }
    if ((!expenses || shiftField.text.trim().isNotEmpty) &&
        (shift == null || shift <= 0)) {
      setState(() => error = 'Ochiq smena ID kiriting.');
      return;
    }
    if (expenses && (category == null || method == null)) {
      setState(() => error = 'Kategoriya va to‘lov usulini tanlang.');
      return;
    }
    if (!expenses && description.text.trim().isEmpty) {
      setState(() => error = 'Sababni kiriting.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.post(widget.kind.path, {
        'amount': decimal(minor(value)),
        'shift': shift,
        if (expenses) ...{
          'category': category,
          'payment_method': method,
          'expense_date': isoDate(date),
          'description': description.text.trim(),
        } else ...{
          'type': direction,
          'reason': description.text.trim(),
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (problem) {
      if (!mounted) return;
      setState(() {
        uncertain =
            problem is! PosError ||
            problem.status == null ||
            problem.status! >= 500;
        error = uncertain
            ? 'Javob kelmadi. Qayta yuborishdan oldin amaliyotlar ro‘yxatini tekshiring.'
            : '$problem';
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _shift(List<Json> shifts) {
    if (!widget.session.can('report.cashier')) {
      return input(
        controller: shiftField,
        label: expenses ? 'Smena ID (ixtiyoriy)' : 'Ochiq smena ID',
        enabled: !busy && !uncertain,
        keyboardType: TextInputType.number,
      );
    }
    final selected = int.tryParse(shiftField.text);
    return AbsorbPointer(
      absorbing: busy || uncertain,
      child: select(
        [
          if (expenses) {'id': 0, 'name': 'Smenasiz'},
          for (final shift in shifts)
            {
              'id': shift['id'],
              'name': '#${shift['id']} · ${shift['cash_register_name'] ?? ''}',
            },
        ],
        selected ?? (expenses ? 0 : null),
        (value) {
          shiftField.text = value == 0 ? '' : '${value ?? ''}';
        },
        label: expenses ? 'Smena (ixtiyoriy)' : 'Ochiq smena',
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(expenses ? 'Xarajat yozish' : 'Kassa amaliyoti'),
        automaticallyImplyLeading: !busy,
      ),
      body: !permitted
          ? const Center(child: Text('Ruxsat yo‘q.'))
          : SafeArea(
              child: FutureBuilder<List<List<Json>>>(
                future: lookups,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          lookups = load();
                        }),
                        child: const Text('Ma’lumotlarni qayta yuklash'),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final lists = snapshot.data!;
                  final categories = expenses
                      ? lists[0]
                            .where((row) => row['is_active'] == true)
                            .toList()
                      : <Json>[];
                  final methods = expenses
                      ? lists[1]
                            .where((row) => row['is_active'] == true)
                            .toList()
                      : <Json>[];
                  final shifts = widget.session.can('report.cashier')
                      ? lists.last
                      : <Json>[];
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (expenses) ...[
                        AbsorbPointer(
                          absorbing: busy || uncertain,
                          child: select(
                            categories,
                            category,
                            (value) => category = value,
                            label: 'Kategoriya',
                          ),
                        ),
                        const SizedBox(height: 16),
                        AbsorbPointer(
                          absorbing: busy || uncertain,
                          child: select(
                            methods,
                            method,
                            (value) => method = value,
                            label: 'To‘lov usuli',
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: busy || uncertain
                              ? null
                              : () async {
                                  final chosen = await showDatePicker(
                                    context: context,
                                    initialDate: date,
                                    firstDate: DateTime(2000),
                                    lastDate: DateTime(2100),
                                  );
                                  if (chosen != null && mounted) {
                                    setState(() => date = chosen);
                                  }
                                },
                          icon: const Icon(Icons.calendar_month),
                          label: Text('Sana · ${isoDate(date)}'),
                        ),
                      ] else ...[
                        AbsorbPointer(
                          absorbing: busy || uncertain,
                          child: select(
                            const [
                              {'id': 'in', 'name': 'Kassaga kirim'},
                              {'id': 'out', 'name': 'Kassadan chiqim'},
                            ],
                            direction,
                            (value) => direction = value as String,
                            label: 'Turi',
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      input(
                        controller: amount,
                        label: 'Summa',
                        enabled: !busy && !uncertain,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _shift(shifts),
                      const SizedBox(height: 16),
                      input(
                        controller: description,
                        label: expenses ? 'Tavsif' : 'Sabab',
                        enabled: !busy && !uncertain,
                        lines: 2,
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 16),
                        alert(error!, danger: true),
                      ],
                    ],
                  );
                },
              ),
            ),
      bottomNavigationBar: permitted
          ? SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: busy
                    ? null
                    : uncertain
                    ? () => Navigator.pop(context)
                    : save,
                child: Text(uncertain ? 'Ro‘yxatni tekshirish' : 'Saqlash'),
              ),
            )
          : null,
    ),
  );
}
