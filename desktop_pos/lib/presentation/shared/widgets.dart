import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';

const ink = Color(0xff001529);
const canvas = Color(0xffeef1f5);
const blue = Color(0xff1677ff);
const red = Color(0xffff4d4f);
const border = Color(0xffd9d9d9);

Widget panel(Widget child, {EdgeInsets padding = const EdgeInsets.all(16)}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );

Widget action(
  String label,
  VoidCallback? callback, {
  IconData? icon,
  String? keyHint,
  bool primary = false,
  bool danger = false,
  double? height,
}) {
  final child = Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 7)],
      Text(label),
      if (keyHint != null) ...[
        const SizedBox(width: 7),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: primary ? Colors.white24 : const Color(0xfff5f5f5),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: Colors.black26),
          ),
          child: Text(keyHint, style: const TextStyle(fontSize: 11)),
        ),
      ],
    ],
  );
  final style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, height ?? 32)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    ),
    foregroundColor: !primary && !danger
        ? null
        : WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? null
                : (primary ? Colors.white : red),
          ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? null
          : primary
          ? (danger ? red : blue)
          : Colors.white,
    ),
    side: primary
        ? null
        : WidgetStatePropertyAll(BorderSide(color: danger ? red : border)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
  );
  return primary
      ? FilledButton(onPressed: callback, style: style, child: child)
      : OutlinedButton(onPressed: callback, style: style, child: child);
}

Widget input({
  String? initial,
  TextEditingController? controller,
  String? label,
  String? hint,
  bool autofocus = false,
  bool secret = false,
  bool enabled = true,
  FocusNode? focus,
  IconData? icon,
  ValueChanged<String>? change,
  ValueChanged<String>? submit,
  int lines = 1,
}) => TextFormField(
  controller: controller,
  initialValue: initial,
  autofocus: autofocus,
  focusNode: focus,
  obscureText: secret,
  enabled: enabled,
  onChanged: change,
  onFieldSubmitted: submit,
  maxLines: lines,
  decoration: InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, size: 20),
  ),
);

class QuantityField extends StatefulWidget {
  const QuantityField({
    super.key,
    required this.value,
    required this.enabled,
    required this.change,
    required this.submit,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> change;
  final ValueChanged<String> submit;

  @override
  State<QuantityField> createState() => _QuantityFieldState();
}

class _QuantityFieldState extends State<QuantityField> {
  late final controller = TextEditingController(text: widget.value);
  late final focus = FocusNode()..addListener(syncValue);

  void syncValue() {
    if (!focus.hasFocus && controller.text != widget.value) {
      controller.text = widget.value;
    }
  }

  @override
  void didUpdateWidget(covariant QuantityField oldWidget) {
    super.didUpdateWidget(oldWidget);
    syncValue();
  }

  @override
  void dispose() {
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => input(
    controller: controller,
    focus: focus,
    enabled: widget.enabled,
    change: widget.change,
    submit: widget.submit,
  );
}

Widget info(String label, Object? value, {bool strong = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Flexible(child: Text(label)),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          '${value ?? '—'}',
          textAlign: TextAlign.right,
          style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
      ),
    ],
  ),
);

void toast(BuildContext context, Object error) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(error is PosError ? error.message : '$error')),
    );
}

Future<bool> confirm(BuildContext context, String title, String button) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        actions: [
          action("Yo'q", () => Navigator.pop(context, false)),
          action(
            button,
            () => Navigator.pop(context, true),
            primary: true,
            danger: true,
          ),
        ],
      ),
    ) ??
    false;

Widget alert(String message, {bool danger = false}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(10),
  decoration: BoxDecoration(
    color: danger ? const Color(0xfffff2f0) : const Color(0xfffffbe6),
    border: Border.all(
      color: danger ? const Color(0xffffccc7) : const Color(0xffffe58f),
    ),
    borderRadius: BorderRadius.circular(6),
  ),
  child: Text(message),
);

Widget modalBody(Widget child, {double width = 520}) => SizedBox(
  width: width,
  child: SingleChildScrollView(child: child),
);

Widget select(
  List<Json> options,
  Object? value,
  ValueChanged<Object?> changed, {
  String? label,
}) => DropdownButtonFormField<Object>(
  initialValue: options.any((item) => item['id'] == value) ? value : null,
  isExpanded: true,
  decoration: InputDecoration(labelText: label),
  items: [
    for (final item in options)
      DropdownMenuItem<Object>(
        value: item['id'],
        child: Text('${item['name']}'),
      ),
  ],
  onChanged: changed,
);
