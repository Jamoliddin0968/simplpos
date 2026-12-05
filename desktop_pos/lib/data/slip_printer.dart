import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:printing/printing.dart';

import 'package:simplpos_cashier/domain/slip.dart';

Future<Uint8List> buildSlip(List<SlipRow> lines) async {
  final data = await rootBundle.load('assets/Roboto-Regular.ttf');
  final font = pdf.Font.ttf(data);
  final doc = pdf.Document(
    theme: pdf.ThemeData.withFont(base: font, bold: font),
  );
  const paper = PdfPageFormat(
    80 * PdfPageFormat.mm,
    200 * PdfPageFormat.mm,
    marginAll: 3 * PdfPageFormat.mm,
  );
  doc.addPage(
    pdf.MultiPage(
      pageFormat: paper,
      build: (_) => [
        for (final line in lines)
          if (line.title.isEmpty)
            pdf.Divider(thickness: 0.7)
          else
            pdf.Padding(
              padding: const pdf.EdgeInsets.symmetric(vertical: 2),
              child: pdf.Row(
                crossAxisAlignment: pdf.CrossAxisAlignment.start,
                children: [
                  pdf.Expanded(
                    child: pdf.Text(
                      line.title,
                      style: pdf.TextStyle(fontSize: line.strong ? 13 : 10),
                    ),
                  ),
                  if (line.value != null) ...[
                    pdf.SizedBox(width: 6),
                    pdf.Text(
                      line.value!,
                      style: pdf.TextStyle(fontSize: line.strong ? 13 : 10),
                    ),
                  ],
                ],
              ),
            ),
      ],
    ),
  );
  return doc.save();
}

Future<void> printSlip(String title, List<SlipRow> lines) async {
  final printable = await buildSlip(lines);
  await Printing.layoutPdf(
    name: title,
    dynamicLayout: false,
    format: const PdfPageFormat(80 * PdfPageFormat.mm, 200 * PdfPageFormat.mm),
    onLayout: (_) async => printable,
  );
}
