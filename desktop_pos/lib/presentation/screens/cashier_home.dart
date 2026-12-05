import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:simplpos_cashier/core/deployment.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/application/cashier_session.dart';
import 'package:simplpos_cashier/application/providers.dart';
import 'package:simplpos_cashier/presentation/shared/widgets.dart';
import 'package:simplpos_cashier/presentation/dialogs/forms.dart';
import 'package:simplpos_cashier/presentation/screens/terminal.dart';

class CashierHome extends ConsumerStatefulWidget {
  const CashierHome({super.key});

  @override
  ConsumerState<CashierHome> createState() => _CashierHomeState();
}

class _CashierHomeState extends ConsumerState<CashierHome> {
  bool busy = false;
  String login = '', password = '', opening = '';
  Cashier get s => ref.read(cashierProvider);

  Future<void> perform(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loginNow() => perform(() async {
    if (login.trim().isEmpty || password.isEmpty) {
      throw const PosError('Login va parolni kiriting.');
    }
    await s.signIn(login.trim(), password);
    password = '';
  });

  Future<void> config() async {
    var url = s.server;
    await formDialog<bool>(
      context,
      title: 'Server sozlamalari',
      content: (_, disabled, submit) => input(
        initial: url,
        label: 'API URL',
        autofocus: true,
        enabled: !disabled,
        change: (v) => url = v,
        submit: (_) => submit(),
      ),
      save: () async {
        await s.configure(url);
        return true;
      },
    );
  }

  Widget card(String title, List<Widget> contents, {double width = 430}) =>
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: width,
            child: panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Divider(height: 24),
                  ...contents,
                ],
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    ref.watch(cashierProvider);
    if (s.user == null) {
      return Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xffe8f0fe), Color(0xfff3f5f8)],
            ),
          ),
          child: card('POS Admin', [
            input(
              label: 'Login',
              autofocus: true,
              icon: Icons.person_outline,
              enabled: !busy,
              change: (v) => login = v,
            ),
            const SizedBox(height: 12),
            input(
              label: 'Parol',
              secret: true,
              icon: Icons.lock_outline,
              enabled: !busy,
              change: (v) => password = v,
              submit: (_) => loginNow(),
            ),
            const SizedBox(height: 16),
            action('Kirish', busy ? null : loginNow, primary: true, height: 40),
            if (!localServiceBuild) ...[
              const SizedBox(height: 10),
              TextButton(
                onPressed: busy ? null : config,
                child: const Text('Server sozlamalari'),
              ),
            ],
          ], width: 360),
        ),
      );
    }
    if (s.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (s.register != null && s.active) {
      final scope = (
        api: s.api,
        shiftId: s.shiftId,
        userId: s.user!['id'] as int,
      );
      return Terminal(key: ValueKey(scope), scope: scope);
    }
    if (s.register == null) {
      return Scaffold(
        body: card('Kassani tanlang', [
          if (s.registers.isEmpty)
            const Text('Faol kassa yo‘q. Admin panelda kassa qo‘shing.'),
          for (final register in s.registers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: action(
                '${register['name']}',
                busy ? null : () => perform(() => s.choose(register)),
                height: 38,
              ),
            ),
          TextButton(
            onPressed: busy ? null : s.signOut,
            child: const Text('Chiqish'),
          ),
        ]),
      );
    }
    final existing = s.shift;
    final title =
        '${s.register!['name']} — ${existing == null ? 'smena yopiq' : 'smena #${s.shiftId}'}';
    return Scaffold(
      body: card(title, [
        if (existing != null) ...[
          alert(
            'Hozir smenada: ${map(existing['active_cashier'])['name'] ?? '—'}. '
            'Smenani qabul qilsangiz, oldingi kassirning ishi tugaydi.',
          ),
          const SizedBox(height: 14),
        ],
        Text(
          existing == null
              ? "Kassadagi boshlang'ich naqd pulni kiriting:"
              : 'Topshirilgan naqd (ixtiyoriy, sanab kiriting):',
        ),
        const SizedBox(height: 8),
        input(
          initial: existing == null ? '0' : '',
          hint: '0',
          autofocus: true,
          enabled: !busy,
          change: (v) => opening = v,
        ),
        const SizedBox(height: 14),
        action(
          existing == null ? 'Smenani ochish' : 'Smenani qabul qilish',
          busy
              ? null
              : () => perform(() async {
                  if (existing == null) {
                    if (minor(opening) < 0) {
                      throw const PosError(
                        'Boshlang‘ich naqd manfiy bo‘lmasligi kerak.',
                      );
                    }
                    await s.openShift(decimal(minor(opening)));
                  } else {
                    await s.takeShift(
                      opening.trim().isEmpty ? '' : decimal(minor(opening)),
                    );
                  }
                  opening = '';
                }),
          primary: true,
          height: 40,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton(
              onPressed: busy
                  ? null
                  : () => perform(() async {
                      opening = '';
                      await s.choose(null);
                    }),
              child: const Text('Boshqa kassa'),
            ),
            TextButton(
              onPressed: busy ? null : s.signOut,
              child: const Text('Chiqish'),
            ),
          ],
        ),
      ]),
    );
  }
}
