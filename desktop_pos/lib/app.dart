import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:simplpos_cashier/core/deployment.dart';

import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/presentation/screens/cashier_home.dart';
import 'package:simplpos_cashier/presentation/screens/local_startup.dart';

class SimplPosApp extends StatelessWidget {
  const SimplPosApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SimplPOS Kassa',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
        primary: blue,
        surface: Colors.white,
        error: red,
      ),
      scaffoldBackgroundColor: canvas,
      visualDensity: VisualDensity.compact,
      textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 14)),
      dialogTheme: DialogThemeData(
        insetPadding: defaultTargetPlatform == TargetPlatform.android
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 12)
            : null,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        titleTextStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: Colors.black87,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 11,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: border),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    ),
    home: localServiceBuild ? const LocalStartup() : const CashierHome(),
  );
}
