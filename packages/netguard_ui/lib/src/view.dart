import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'audit.dart';
import 'check.dart';
import 'controller.dart';
import 'link.dart';
import 'managers.dart';
import 'model.dart';
import 'passes.dart';
import 'profiles.dart';
import 'protect.dart';
import 'schedules.dart';
import 'setup.dart';
import 'shared.dart';
import 'log.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';

/// Bir cihazın Güvenlik ağı sayfası. Kaydırma ve başlık uygulamanındır.
class GuardView extends StatefulWidget {
  const GuardView({super.key, required this.controller, this.peers, this.onSetup, this.installer});
  final GuardController controller;

  /// Verilirse kurallar öteki cihazlarla ortak olabilir.
  final GuardPeers? peers;

  /// Cihazın başında motorun izin ekranını açar (Android).
  final Future<void> Function()? onSetup;

  /// Cihazın başında motoru kurar ve günceller.
  final GuardInstaller? installer;

  @override
  State<GuardView> createState() => _GuardViewState();
}

class _GuardViewState extends State<GuardView> {
  bool _busy = false;
  bool _keyReady = false;

  GuardController get c => widget.controller;

  late final GuardShare? _share = widget.peers == null ? null : GuardShare(c, widget.peers!);

  @override
  void initState() {
    super.initState();
    _share;
    unawaited(_checkKey());
  }

  @override
  void dispose() {
    _share?.dispose();
    super.dispose();
  }

  Future<void> _checkKey() async {
    try {
      final ok = await c.approver?.available() ?? false;
      if (mounted) setState(() => _keyReady = ok);
    } on GuardException {
      return; // onay yoksa parola sorulur
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    await guardTry(context, f);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _unlock({bool password = false}) => _run(() => _open(c, password: password));

  Future<void> _open(GuardController c, {bool password = false}) async {
    if (!password && await c.unlockWithKey(title: 'Güvenlik ağını aç', cancel: 'Parola kullan')) return;
    if (!mounted) return;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SecretDialog(
        title: 'Güvenlik ağını aç',
        windows: !(c.status?.parentPassword ?? false),
        submit: (p, account) => c.unlock(p, account: account),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(context)),
  );

  List<Widget> _body(BuildContext context) {
    final s = c.status;
    final setup = widget.installer == null || !c.local
        ? null
        : SetupCard(installer: widget.installer!, onDone: c.refresh);
    if (s == null) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: c.error == null
                ? const CircularProgressIndicator()
                : Text(c.error!.message, textAlign: TextAlign.center),
          ),
        ),
        if (c.error != null)
          Center(
            child: FilledButton(onPressed: c.refresh, child: const Text('Yeniden dene')),
          ),
        if (c.waiting) _waiting(false),
      ];
    }
    return [
      ?setup,
      // Kurma kartı aynı şeyi söyler.
      if (_notice(s) case final n? when setup == null || s.state != 'absent') Group(children: [n]),
      if (s.ready && !s.hasManager && !c.local)
        const Group(
          children: [
            GuardRow(
              icon: Icons.person_add_alt,
              title: 'Yönetici seçilmemiş',
              subtitle: 'Denetlenecek cihazın başında Uzaktan Kontrol uygulamasını açın; Güvenlik ağı sayfasında bu telefonu yönetici seçin.',
            ),
          ],
        ),
      if (s.ready && s.hasManager && !s.manager)
        Group(
          children: [
            GuardRow(
              icon: Icons.shield_outlined,
              title: 'Güvenlik ağı kurulu',
              subtitle: c.local
                  ? 'Bu cihazda bazı siteler kapalı olabilir. Bir site neden kapalı, yöneticiye sorun.'
                  : 'Kuralları başka bir cihaz yönetiyor. Bu cihazdan görülemez ve değiştirilemez.',
            ),
          ],
        ),
      if (s.ready && c.local && !s.hasManager)
        const Group(
          children: [
            GuardRow(
              icon: Icons.person_add_alt,
              title: 'Yönetici seçilmemiş',
              subtitle: 'Kuralları gönderecek cihazı seçin. Hiçbir site kapalı değil.',
            ),
          ],
        ),
      if (c.waiting && !s.unlocked) _waiting(s.ready),
      if (s.ready && c.local && s.health.problem != null) _problem(s.health.problem!),
      if (s.ready && (s.manager || c.local) && !s.unlocked)
        s.ownPassword && !s.parentPassword ? _noPassword() : _lock(s),
      if (s.ready && c.local && s.unlocked) ...[
        ManagersView(controller: c),
        if (s.ownPassword || s.audit)
          Group(
            children: [
              if (s.ownPassword)
                GuardRow(
                  icon: Icons.password,
                  title: 'Ebeveyn parolasını değiştir',
                  onTap: _busy ? null : _setPassword,
                ),
              if (s.audit) _auditRow(context),
            ],
          ),
      ],
      if (s.ready && s.manager && s.unlocked) ..._rules(context, s),
    ];
  }

  Widget _waiting(bool ready) => Group(
    children: [
      GuardRow(
        icon: Icons.schedule,
        title: '${c.waitingCount} değişiklik bekliyor',
        subtitle: ready ? 'Göndermek için açın.' : 'Cihaza ulaşılınca bu sayfadan gönderilir.',
      ),
    ],
  );

  Widget? _notice(GuardStatus s) {
    final danger = Theme.of(context).colorScheme.error;
    return switch (s.state) {
      'absent' => const GuardRow(
        icon: Icons.shield_outlined,
        title: 'Güvenlik ağı bu cihazda kurulu değil',
        subtitle: 'Siteleri kapatmak için cihaza ayrıca kurulur.',
      ),
      'stopped' => GuardRow(
        icon: Icons.warning_amber,
        iconColor: danger,
        title: 'Güvenlik ağı çalışmıyor',
        subtitle: 'İnternet açık; kurallar uygulanmıyor. Cihazı yeniden başlatmayı deneyin.',
      ),
      'update' => GuardRow(
        icon: Icons.system_update_alt,
        title: 'Güncelle',
        subtitle: s.updateApp
            ? 'Cihazdaki Güvenlik ağı daha yeni. Uzaktan Kontrol uygulamasını güncelleyin; bu arada eski kurallar çalışır.'
            : 'Cihazdaki Güvenlik ağı eski. Onu güncelleyin; bu arada eski kurallar çalışır.',
      ),
      _ => null,
    };
  }

  Widget _problem(String problem) => Group(
    children: [
      GuardRow(
        icon: Icons.warning_amber,
        iconColor: Theme.of(context).colorScheme.error,
        title: problem == 'vpn_permission' ? 'İzin gerekiyor' : 'Kurallar uygulanamıyor',
        subtitle: problemText(problem),
        end: widget.onSetup != null && (problem == 'vpn_permission' || problem == 'vpn')
            ? TextButton(onPressed: _busy ? null : () => _run(widget.onSetup!), child: const Text('İzin ver'))
            : null,
      ),
    ],
  );

  Widget _noPassword() => Group(
    children: [
      GuardRow(
        icon: Icons.password,
        title: 'Ebeveyn parolası belirlenmemiş',
        subtitle: c.local
            ? 'Yöneticiyi seçmek ve kuralları değiştirmek için bu parola sorulur. Telefonu kullanan çocuk bilmemeli.'
            : 'Denetlenecek telefonda Uzaktan Kontrol uygulamasını açın; Güvenlik ağı sayfasında parolayı belirleyin.',
        end: c.local ? TextButton(onPressed: _busy ? null : _setPassword, child: const Text('Belirle')) : null,
      ),
    ],
  );

  Future<void> _setPassword() => showDialog<void>(
    context: context,
    builder: (_) => NewPasswordDialog(submit: c.setPassword),
  );

  Widget _auditRow(BuildContext context) => GuardRow(
    icon: Icons.fact_check_outlined,
    title: 'Denetim günlüğü',
    subtitle: 'Kim, ne zaman, neyi değiştirdi; site adı yazılmaz',
    onTap: () => pushGuardPage(context, 'Denetim günlüğü', AuditView(controller: c)),
  );

  Widget _lock(GuardStatus s) {
    final key = _keyReady && s.hasKey;
    return Group(
      children: [
        GuardRow(
          icon: Icons.lock_outline,
          title: c.local
              ? 'Yöneticiyi görmek ya da değiştirmek için parola gerekir'
              : 'Kuralları görmek için onay gerekir',
          subtitle: key
              ? 'Parmak izi ya da parola'
              : (s.parentPassword ? 'Ebeveyn parolası' : 'Windows yöneticisinin parolası'),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              if (key)
                TextButton(onPressed: _busy ? null : () => _unlock(password: true), child: const Text('Parola kullan')),
              FilledButton(onPressed: _busy ? null : _unlock, child: const Text('Aç')),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _rules(BuildContext context, GuardStatus s) {
    final list = c.list;
    if (list == null) {
      return const [
        Center(
          child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
        ),
      ];
    }
    final d = c.delivery;
    final scheme = Theme.of(context).colorScheme;
    return [
      Group(
        children: [
          if (s.rulesLost)
            GuardRow(
              icon: Icons.warning_amber,
              iconColor: scheme.error,
              title: 'Kurallar okunamadı',
              subtitle: 'Cihazdaki kural dosyası bozulmuştu; kuralları yeniden ekleyin.',
            ),
          if (s.zoneChanged)
            GuardRow(
              icon: Icons.warning_amber,
              iconColor: scheme.error,
              title: 'Cihazın saat dilimi değişti',
              subtitle: 'Saat kuralları eski dilimle sürüyor. Yeni dilime geçmek için bir saat kuralını değiştirin.',
            ),
          if (c.rejected case final e?)
            GuardRow(
              icon: Icons.warning_amber,
              iconColor: scheme.error,
              title: 'Bekleyen değişiklik yapılamadı',
              subtitle: e.message,
            ),
          Semantics(
            liveRegion: true,
            child: GuardRow(
              icon: switch (d) {
                GuardDelivery.pending => Icons.schedule,
                GuardDelivery.sent => Icons.send_outlined,
                GuardDelivery.applied => Icons.check_circle_outline,
              },
              iconColor: d == GuardDelivery.sent && c.health.problem != null ? scheme.error : null,
              title: deliveryTitles[d]!,
              subtitle: deliveryHint(d, c.health),
              end: d == GuardDelivery.pending
                  ? TextButton(onPressed: _busy ? null : () => _run(c.flush), child: const Text('Gönder'))
                  : null,
            ),
          ),
        ],
      ),
      Group(
        title: 'İnternet',
        children: [
          RadioGroup<GuardMode>(
            groupValue: list.mode,
            onChanged: (m) {
              if (m != null && m != list.mode) _run(() => _setMode(m));
            },
            child: Column(
              children: [
                for (final m in GuardMode.values)
                  if (m != GuardMode.allowlist || s.features.contains('allowlist'))
                    RadioListTile<GuardMode>(value: m, title: Text(modeTitles[m]!), subtitle: Text(modeHints[m]!)),
              ],
            ),
          ),
        ],
      ),
      if (s.features.contains('passes')) PassesGroup(controller: c, onRun: _run),
      SitesView(controller: c, onRun: _run),
      if (s.features.contains('schedules')) SchedulesGroup(controller: c, onRun: _run),
      if (s.features.contains('profiles')) ProfilesGroup(controller: c, onRun: _run),
      if (s.features.contains('protect')) ProtectGroup(controller: c, onRun: _run),
      if (_share case final h? when h.peers.others.isNotEmpty)
        SharedGroup(share: h, unlock: (x) => _run(() => _open(x))),
      Group(
        children: [
          if (s.features.contains('check'))
            GuardRow(
              icon: Icons.help_outline,
              title: 'Site neden kapalı?',
              subtitle: 'Bir adresin şu anki durumu ve nedeni',
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => CheckDialog(controller: c),
              ),
            ),
          if (s.features.contains('log'))
            GuardRow(
              icon: Icons.history,
              title: 'Kapatılan siteler',
              subtitle: 'Son 24 saat; açılan siteler kaydedilmez',
              onTap: () => pushGuardPage(context, 'Kapatılan siteler', LogView(controller: c)),
            ),
          GuardRow(
            icon: Icons.admin_panel_settings_outlined,
            title: 'Yönetici',
            subtitle: s.backup ? 'Bu cihaz yedek yönetici' : 'Kuralları bu cihaz gönderiyor',
            onTap: () => pushGuardPage(context, 'Yönetici', ManagersView(controller: c)),
          ),
          if (s.audit) _auditRow(context),
          if (_keyReady && !s.hasKey)
            GuardRow(
              icon: Icons.fingerprint,
              title: 'Parmak iziyle aç',
              subtitle: 'Bundan sonra parola yerine parmak izi ya da ekran kilidi',
              end: TextButton(onPressed: _busy ? null : () => _run(c.addKey), child: const Text('Kullan')),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          'Yeni kapatılan bir site, açık bir sekmede bir süre daha çalışabilir.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
        ),
      ),
    ];
  }

  Future<void> _setMode(GuardMode m) async {
    if (m == GuardMode.closed &&
        !await guardConfirm(
          context,
          title: 'Bütün siteler kapansın mı?',
          body: 'İnternet kullanan programlar da çalışmaz. Uzaktan kontrol aynı ağda çalışmaya devam eder.',
          yes: 'Kapat',
        )) {
      return;
    }
    await c.edit(GuardEdit.mode(m));
  }
}
