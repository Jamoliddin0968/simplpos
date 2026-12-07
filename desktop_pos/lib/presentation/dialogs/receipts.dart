import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/domain/slip.dart';
import 'package:simplpos_cashier/data/slip_printer.dart';

Future<void> showReceipt(BuildContext context, Json store, Json sale) {
  final android = defaultTargetPlatform == TargetPlatform.android;
  final entries = [
    if (android) entry('SimplPOS savdo kvitansiyasi · hisob uchun', null, true),
    ...receiptRows(store, sale),
  ];
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Chek ${sale['number']}'),
      content: modalBody(
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in entries)
                if (item.title.isEmpty)
                  const Divider(height: 12)
                else if (item.value == null)
                  Text(
                    item.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Courier New',
                      fontSize: 12,
                      fontWeight: item.strong
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  )
                else
                  info(item.title, item.value, strong: item.strong),
            ],
          ),
        ),
        width: 400,
      ),
      actions: [
        action(
          android ? 'Yopish' : 'Yangi chek (Esc)',
          () => Navigator.pop(context),
        ),
        action(
          'Chop etish',
          () => _print(context, 'Chek ${sale['number']}', entries),
          primary: true,
          icon: Icons.print_outlined,
        ),
      ],
    ),
  );
}

Future<void> showReport(BuildContext context, Json report) {
  final closed = report['z_number'] != null;
  final title = closed
      ? 'Z-hisobot №${report['z_number']}'
      : 'X-hisobot (joriy holat)';
  final lines = reportRows(report);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: modalBody(
        Column(
          children: [
            for (final line in lines.skip(1))
              if (line.title.isEmpty)
                const Divider()
              else
                info(line.title, line.value ?? '', strong: line.strong),
          ],
        ),
        width: 680,
      ),
      actions: [
        if (closed)
          action(
            'Chop etish',
            () => _print(context, title, lines),
            icon: Icons.print_outlined,
          ),
        action('Yopish', () => Navigator.pop(context), primary: true),
      ],
    ),
  );
}

Future<void> _print(
  BuildContext context,
  String title,
  List<SlipRow> lines,
) async {
  try {
    await printSlip(title, lines);
  } catch (error) {
    if (context.mounted) toast(context, PosError('Chop etib bo‘lmadi: $error'));
  }
}
