import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/presentation/screens/cashier_home.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';

class LocalStartup extends ConsumerWidget {
  const LocalStartup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(localReadinessProvider);
    if (ready.value == true) return const CashierHome();

    return Scaffold(
      body: Center(
        child: panel(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ready.isLoading) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                const Text('Kassa ishga tushmoqda…'),
              ] else ...[
                const Text('Mahalliy SimplPOS serveri ishlamayapti.'),
                const SizedBox(height: 12),
                action(
                  'Qayta urinish',
                  () => ref.invalidate(localReadinessProvider),
                  primary: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
