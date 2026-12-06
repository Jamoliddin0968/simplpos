import 'dart:math';

typedef Json = Map<String, dynamic>;

Json map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Json> rows(Object? value) => switch (value) {
  final List entries => entries.map(map).toList(),
  final Map page => rows(page['results']),
  _ => [],
};

num number(Object? value) {
  final parsed = value is num
      ? value
      : num.tryParse('${value ?? ''}'.replaceAll(' ', '').replaceAll(',', '.'));
  return parsed != null && parsed.isFinite ? parsed : 0;
}

int minor(Object? value) => (number(value) * 100).round();
String decimal(int value) => (value / 100).toStringAsFixed(2);
String quantity(num value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

String money(Object? value) {
  final amount = minor(value);
  final sections = decimal(amount.abs()).split('.');
  final digits = sections[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  return '${amount < 0 ? '−' : ''}$digits${sections[1] == '00' ? '' : '.${sections[1]}'}';
}

String isoDate(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

String timeText(Object? raw) {
  final time = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (time == null) return '';
  return '${isoDate(time).split('-').reversed.join('.')} '
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

String checkoutKey() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final value = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return [
    value.substring(0, 8),
    value.substring(8, 12),
    value.substring(12, 16),
    value.substring(16, 20),
    value.substring(20),
  ].join('-');
}

class PosError implements Exception {
  const PosError(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

String statusName(Object? status) =>
    const {
      'draft': 'Qoralama',
      'open': 'Ochiq',
      'active': 'Faol',
      'closed': 'Yopiq',
      'received': 'Qabul qilingan',
      'approved': 'Tasdiqlangan',
      'counting': 'Sanalmoqda',
      'completed': 'Yakunlangan',
      'partially_returned': 'Qisman qaytarilgan',
      'returned': 'Qaytarilgan',
      'cancelled': 'Bekor qilingan',
    }[status] ??
    '${status ?? ''}';
