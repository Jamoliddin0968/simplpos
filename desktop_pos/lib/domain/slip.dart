import 'package:simplpos_cashier/core/values.dart';

typedef SlipRow = ({String title, String? value, bool strong});

SlipRow entry(String title, [String? value, bool strong = false]) =>
    (title: title, value: value, strong: strong);

List<SlipRow> receiptRows(Json store, Json sale) {
  final discount =
      minor(sale['items_discount']) + minor(sale['receipt_discount']);
  final payments = rows(sale['payments']);
  final change = payments.fold(0, (sum, p) => sum + minor(p['change_amount']));
  return [
    entry('${store['name'] ?? "Do'kon"}', null, true),
    if ('${store['address'] ?? ''}'.isNotEmpty) entry('${store['address']}'),
    if ('${store['phone'] ?? ''}'.isNotEmpty) entry('Tel: ${store['phone']}'),
    if ('${store['inn'] ?? ''}'.isNotEmpty) entry('STIR: ${store['inn']}'),
    if ('${store['receipt_header'] ?? ''}'.isNotEmpty)
      entry('${store['receipt_header']}'),
    entry(''),
    entry('Chek', '${sale['number']}'),
    entry('Sana', timeText(sale['created_at'])),
    entry('Kassir', '${sale['cashier_name'] ?? '—'}'),
    if (sale['customer_name'] != null)
      entry('Mijoz', '${sale['customer_name']}'),
    entry(''),
    for (final line in rows(sale['items'])) ...[
      entry(
        '${line['product_name']}${{'dona', 'kg'}.contains(line['package_name']) ? '' : " (${line['package_name']})"}',
      ),
      entry(
        '${quantity(number(line['quantity']))} x ${money(line['unit_price'])}',
        money(line['total']),
      ),
      if (minor(line['discount_amount']) > 0)
        entry(
          line['promotion_name'] == null
              ? 'Chegirma'
              : 'Aksiya: ${line['promotion_name']}',
          '−${money(line['discount_amount'])}',
        ),
    ],
    entry(''),
    if (discount > 0) entry('Chegirma', '−${money(decimal(discount))}'),
    entry('JAMI', money(sale['total_amount']), true),
    if (minor(sale['vat_amount']) > 0)
      entry('shu jumladan QQS', money(sale['vat_amount'])),
    for (final payment in payments)
      entry(
        '${payment['payment_method_name']}',
        money(payment['received_amount'] ?? payment['amount']),
      ),
    if (change > 0) entry('Qaytim', money(decimal(change))),
    if (minor(sale['debt_amount']) > 0) ...[
      entry('Nasiya', money(sale['debt_amount']), true),
      if (sale['debt_due_date'] != null)
        entry(
          "To'lov muddati",
          '${sale['debt_due_date']}'.split('-').reversed.join('.'),
        ),
    ],
    entry(''),
    entry(
      '${store['receipt_footer']?.toString().isNotEmpty == true ? store['receipt_footer'] : 'Xaridingiz uchun rahmat!'}',
    ),
  ];
}

List<SlipRow> reportRows(Json report) => [
  entry(
    report['z_number'] == null
        ? 'X-hisobot'
        : 'Z-hisobot №${report['z_number']}',
    null,
    true,
  ),
  entry('Kassa', '${report['cash_register']}'),
  entry('Ochilgan', timeText(report['opened_at'])),
  if (report['closed_at'] != null)
    entry('Yopilgan', timeText(report['closed_at'])),
  entry('Cheklar', '${report['sales_count'] ?? 0}'),
  entry('Bekor qilingan', '${report['cancelled_count'] ?? 0}'),
  for (final field in <String, String>{
    'opening_cash': 'Boshlang‘ich naqd',
    'subtotal': 'Oraliq summa',
    'discount': 'Chegirma',
    'total': 'Jami sotuv',
    'vat': 'QQS',
    'debt_given': 'Nasiya',
    'returns_total': 'Qaytarishlar',
    'customer_payments': 'Qarz to‘lovlari',
    'expenses': 'Xarajatlar',
    'cash_in': 'Kassa kirim',
    'cash_out': 'Kassa chiqim',
  }.entries)
    entry(field.value, money(report[field.key])),
  entry(''),
  for (final row in rows(report['by_method'])) ...[
    entry('${row['payment_method']}', null, true),
    entry('Kutilgan', money(row['expected'])),
    if (row['actual'] != null) entry('Haqiqiy', money(row['actual'])),
    if (row['difference'] != null) entry('Farq', money(row['difference'])),
  ],
  if (rows(report['cashiers']).isNotEmpty) entry('Kassirlar', null, true),
  for (final row in rows(report['cashiers']))
    entry('${row['cashier']}', timeText(row['started_at'])),
];
