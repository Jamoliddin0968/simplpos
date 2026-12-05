import 'package:simplpos_cashier/core/values.dart';

class CartLine {
  CartLine(Json input)
    : item = {...input},
      count = number(input['quantity']) > 0 ? number(input['quantity']) : 1,
      discount = minor(input['discount_amount']),
      marks = List<String>.from(input['marking_codes'] as List? ?? const []);

  final Json item;
  num count;
  int discount;
  List<String> marks;

  bool get weighted => item['is_weighted'] == true || item['scale'] == true;
  bool get marked => item['requires_marking'] == true;
  bool get needsMarks => marked && marks.length != count.round();
  String get name => '${item['product_name']}';
  String get package => '${item['package_name'] ?? ''}';
  int get packageId => item['package_id'] as int;

  Json get payload => {
    'package_id': packageId,
    'quantity': quantity(count),
    'discount_amount': decimal(discount),
    'marking_codes': marks,
  };

  Json get saved => {...item, ...payload};
}
