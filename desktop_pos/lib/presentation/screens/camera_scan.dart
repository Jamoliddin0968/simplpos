import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

Future<String?> scanWithCamera(BuildContext context) => Navigator.of(
  context,
).push<String>(MaterialPageRoute(builder: (_) => const _CameraScan()));

class _CameraScan extends StatefulWidget {
  const _CameraScan();

  @override
  State<_CameraScan> createState() => _CameraScanState();
}

class _CameraScanState extends State<_CameraScan> {
  bool read = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Shtrix-kodni skanerlang')),
    body: MobileScanner(
      errorBuilder: (context, error) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Kamera ishlamadi. Kamera ruxsatini tekshiring yoki kodni qo‘lda kiriting.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
      onDetect: (capture) {
        if (read) return;
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value == null || value.trim().isEmpty) continue;
          read = true;
          Navigator.pop(context, value);
          return;
        }
      },
    ),
  );
}
