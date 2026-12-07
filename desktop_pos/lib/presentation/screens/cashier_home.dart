import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'store_management.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:simplpos_cashier/core/deployment.dart';

import 'package:simplpos_cashier/core/values.dart';
import 'package:simplpos_cashier/features/offline/offline_screen.dart';
import 'package:simplpos_cashier/features/offline/offline_store.dart';
import 'package:simplpos_cashier/data/windows_update.dart';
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
  late bool showManagement = android;
  bool get android => defaultTargetPlatform == TargetPlatform.android;

  bool get supportsManagement => const {
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  }.contains(defaultTargetPlatform);

  void openManagement() => setState(() => showManagement = true);

  void signOut() {
    showManagement = android;
    s.signOut();
  }

  String login = '', password = '', opening = '';
  Cashier get s => ref.read(cashierProvider);

  WindowsUpdate? update;
  Future<Json?>? localOffline;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) localOffline = OfflineStore.device.state();
    if (WindowsUpdate.enabled && !localServiceBuild) checkUpdate();
  }

  Future<void> checkUpdate() async {
    try {
      final available = await WindowsUpdate.check();
      if (mounted) setState(() => update = available);
    } on Exception {
      // An unavailable release server must not prevent signing in.
    }
  }

  Future<void> installUpdate(WindowsUpdate available) => perform(() async {
    if (s.user != null && (s.register == null || s.shift != null)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('SimplPOS ${available.version}'),
        content: const Text(
          'Yangilanish yuklanadi va o‘rnatish dasturi ochiladi. '
          'Hozirgi kassa oynasi yopiladi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Bekor qilish'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('O‘rnatish'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await available.install();
  });

  Widget updateButton(WindowsUpdate available) => TextButton(
    onPressed: busy ? null : () => installUpdate(available),
    child: Text('Yangilash · ${available.version}'),
  );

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
    await s.signIn(login.trim(), password, allowManagement: supportsManagement);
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
      SafeArea(
        child: Center(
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
        ),
      );

  Widget signInScreen() {
    final loginInput = input(
      label: android ? 'Login' : null,
      hint: android ? null : 'Loginni kiriting',
      autofocus: !android,
      icon: android ? Icons.person_outline : null,
      enabled: !busy,
      change: (value) => login = value,
    );
    final passwordInput = input(
      label: android ? 'Parol' : null,
      hint: android ? null : 'Parolni kiriting',
      secret: true,
      icon: android ? Icons.lock_outline : null,
      enabled: !busy,
      change: (value) => password = value,
      submit: (_) => loginNow(),
    );
    final settings = <Widget>[
      if (update case final available?) updateButton(available),
      if (!localServiceBuild)
        TextButton(
          onPressed: busy ? null : config,
          child: const Text('Server sozlamalari'),
        ),
    ];

    if (android) {
      return Scaffold(
        body: card('SimplPOS', [
          loginInput,
          const SizedBox(height: 12),
          passwordInput,
          const SizedBox(height: 16),
          action('Kirish', busy ? null : loginNow, primary: true, height: 40),
          if (settings.isNotEmpty) const SizedBox(height: 10),
          ...settings,
        ], width: 360),
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );
    Widget field(String label, Widget control) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Theme(
          data: theme.copyWith(
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              fillColor: colors.surfaceContainerHigh,
              constraints: const BoxConstraints(minHeight: 64),
              contentPadding: const EdgeInsets.all(22),
              border: border,
              enabledBorder: border,
            ),
          ),
          child: control,
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final spacious = box.maxHeight >= 780 && box.maxWidth >= 850;
            final verticalScale = (box.maxHeight / 1080).clamp(0.62, 1.0);
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                spacious ? 76 * verticalScale : 24,
                20,
                24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 758),
                  child: Column(
                    children: [
                      Text(
                        'SimplPOS',
                        style: theme.textTheme.displayMedium?.copyWith(
                          color: colors.primary,
                          fontSize: spacious ? 54 : 40,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: spacious ? 104 * verticalScale : 24),
                      SizedBox(
                        width: double.infinity,
                        child: Material(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(
                            spacious ? 50 : 24,
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: spacious ? 114 : 24,
                              vertical: spacious ? 76 * verticalScale : 20,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Tizimga kirish',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineLarge
                                      ?.copyWith(fontSize: spacious ? 44 : 30),
                                ),
                                SizedBox(height: 24 * verticalScale),
                                Text(
                                  'Davom etish uchun login va parolni kiriting',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyLarge,
                                ),
                                SizedBox(
                                  height: spacious ? 52 * verticalScale : 14,
                                ),
                                field('Login', loginInput),
                                SizedBox(
                                  height: spacious ? 28 * verticalScale : 10,
                                ),
                                field('Parol', passwordInput),
                                SizedBox(height: 32 * verticalScale),
                                Center(
                                  child: SizedBox(
                                    width: 144,
                                    child: action(
                                      'Kirish',
                                      busy ? null : loginNow,
                                      primary: true,
                                      height: 64,
                                    ),
                                  ),
                                ),
                                if (settings.isNotEmpty)
                                  Center(child: Wrap(children: settings)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(cashierProvider);
    if (s.user == null && localOffline != null) {
      return FutureBuilder<Json?>(
        future: localOffline,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError || snapshot.data != null) {
            return Scaffold(
              body: card('Oflayn kassa', [
                if (snapshot.hasError) Text('${snapshot.error}'),
                FilledButton(
                  onPressed: () async {
                    if (!snapshot.hasError) {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => const OfflineScreen(),
                        ),
                      );
                    }
                    if (mounted) {
                      setState(
                        () => localOffline = OfflineStore.device.state(),
                      );
                    }
                  },
                  child: Text(
                    snapshot.hasError
                        ? 'Qayta urinish'
                        : 'Oflayn smenani davom ettirish',
                  ),
                ),
              ]),
            );
          }
          return signInScreen();
        },
      );
    }
    if (s.user == null) return signInScreen();

    if (s.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (supportsManagement &&
        s.canManageStore &&
        (showManagement || !s.canUseRegister)) {
      return StoreManagement(
        key: ObjectKey(s.api),
        session: s,
        onCashier: s.canUseRegister
            ? () => setState(() => showManagement = false)
            : null,
        onSignOut: signOut,
      );
    }
    if (s.register != null && s.active) {
      final scope = (
        api: s.api,
        shiftId: s.shiftId,
        userId: s.user!['id'] as int,
      );
      return Terminal(
        key: ValueKey(scope),
        scope: scope,
        onManagement: supportsManagement && s.canManageStore
            ? openManagement
            : null,
        onSignOut: signOut,
      );
    }
    if (s.register == null) {
      return Scaffold(
        body: card('Kassani tanlang', [
          if (supportsManagement && s.canManageStore)
            TextButton(
              onPressed: openManagement,
              child: const Text('Boshqaruv'),
            ),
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
            onPressed: busy ? null : signOut,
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
        if (supportsManagement && s.canManageStore)
          TextButton(onPressed: openManagement, child: const Text('Boshqaruv')),
        if (existing == null && update != null) updateButton(update!),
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
          autofocus: !android,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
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
              onPressed: busy ? null : signOut,
              child: const Text('Chiqish'),
            ),
          ],
        ),
      ]),
    );
  }
}
