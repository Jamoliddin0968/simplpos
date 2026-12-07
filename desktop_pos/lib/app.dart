import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:simplpos_cashier/core/deployment.dart';

import 'package:simplpos_cashier/presentation/screens/cashier_home.dart';
import 'package:simplpos_cashier/presentation/screens/local_startup.dart';

class SimplPosApp extends StatelessWidget {
  const SimplPosApp({super.key});

  @override
  Widget build(BuildContext context) {
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    final accent = desktop ? const Color(0xfffac1d9) : const Color(0xfff1b5c8);
    final colors =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: accent,
          onPrimary: desktop
              ? const Color(0xff292c2d)
              : const Color(0xff321924),
          primaryContainer: const Color(0xff593345),
          onPrimaryContainer: const Color(0xffffd9e6),
          secondaryContainer: const Color(0xff593345),
          onSecondaryContainer: const Color(0xffffd9e6),
          surface: desktop ? const Color(0xff111315) : const Color(0xff17191d),
          surfaceContainerLow: desktop
              ? const Color(0xff292c2d)
              : const Color(0xff202329),
          surfaceContainer: desktop
              ? const Color(0xff292c2d)
              : const Color(0xff262a31),
          surfaceContainerHigh: desktop
              ? const Color(0xff3d4142)
              : const Color(0xff30353d),
          surfaceContainerHighest: desktop
              ? const Color(0xff434747)
              : const Color(0xff393e46),
          onSurface: const Color(0xfff5f2f4),
          onSurfaceVariant: const Color(0xffc9c3ca),
          outline: const Color(0xff89838b),
          outlineVariant: const Color(0xff44434b),
        );
    final corners = BorderRadius.circular(12);
    final shape = RoundedRectangleBorder(borderRadius: corners);
    final fieldBorder = OutlineInputBorder(
      borderRadius: corners,
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return MaterialApp(
      title: 'SimplPOS Kassa',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: colors.surface,
        visualDensity: VisualDensity.compact,
        textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 14)),
        appBarTheme: AppBarTheme(
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: colors.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        cardTheme: CardThemeData(
          color: colors.surfaceContainerLow,
          elevation: 0,
          shape: shape,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: colors.surfaceContainerLow,
          indicatorColor: colors.secondaryContainer,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(shape: shape),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(shape: shape),
        ),
        dialogTheme: DialogThemeData(
          insetPadding: defaultTargetPlatform == TargetPlatform.android
              ? const EdgeInsets.all(12)
              : null,
          backgroundColor: colors.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          shape: shape,
        ),
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: colors.surfaceContainerLow,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: fieldBorder,
          enabledBorder: fieldBorder,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: localServiceBuild ? const LocalStartup() : const CashierHome(),
    );
  }
}
