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
import 'language.dart';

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
    if (!password &&
        await c.unlockWithKey(
          title: tx('Güvenlik ağını aç', 'Unlock Network Guard'),
          cancel: tx('Parola kullan', 'Use password'),
        ))
      return;
    if (!mounted) return;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SecretDialog(
        title: tx('Güvenlik ağını aç', 'Unlock Network Guard'),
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
    final setup = widget.installer == null || !(c.local || c.own)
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
            child: FilledButton(onPressed: c.refresh, child: Text(tx('Yeniden dene', 'Try again'))),
          ),
        if (c.waiting) _waiting(false),
      ];
    }
    return [
      ?setup,
      // Kurma kartı aynı şeyi söyler.
      if (_notice(s) case final n? when setup == null || s.state != 'absent') Group(children: [n]),
      if (s.ready && !s.hasManager && !c.local && !c.own)
        Group(
          children: [
            GuardRow(
              icon: Icons.person_add_alt,
              title: tx('Yönetici seçilmemiş', 'No manager chosen'),
              subtitle: tx(
                'Denetlenecek cihazın başında Uzaktan Kontrol uygulamasını açın; Güvenlik ağı sayfasında bu telefonu yönetici seçin.',
                'Open the Remote Control app on the device to be supervised; choose this phone as manager on the Network Guard page.',
              ),
            ),
          ],
        ),
      if (s.ready && s.hasManager && !s.manager)
        Group(
          children: [
            GuardRow(
              icon: Icons.shield_outlined,
              title: tx('Güvenlik ağı kurulu', 'Network Guard is installed'),
              subtitle: c.local
                  ? tx(
                      'Bu cihazda bazı siteler kapalı olabilir. Bir site neden kapalı, yöneticiye sorun.',
                      'Some sites may be blocked on this device. Ask the manager why a site is blocked.',
                    )
                  : c.own
                  ? tx(
                      'Kuralları başka bir cihaz yönetiyor. Buradan yönetmek için Uzaktan Kontrol’ün Güvenlik ağı sayfasında o cihazı yöneticilikten çıkarın.',
                      'Another device manages the rules. To manage them here, remove that device as manager on the Network Guard page of Remote Control.',
                    )
                  : tx(
                      'Kuralları başka bir cihaz yönetiyor. Bu cihazdan görülemez ve değiştirilemez.',
                      'Another device manages the rules. They can\'t be seen or changed from this device.',
                    ),
            ),
          ],
        ),
      if (s.ready && c.local && !s.hasManager)
        Group(
          children: [
            GuardRow(
              icon: Icons.person_add_alt,
              title: tx('Yönetici seçilmemiş', 'No manager chosen'),
              subtitle: tx(
                'Kuralları gönderecek cihazı seçin. Hiçbir site kapalı değil.',
                'Choose the device that will send the rules. No site is blocked.',
              ),
            ),
          ],
        ),
      if (c.waiting && !s.unlocked) _waiting(s.ready),
      if (s.ready && (c.local || c.own) && s.health.problem != null) _problem(s.health.problem!),
      if (s.ready && (s.manager || c.local || c.own && !s.hasManager) && !s.unlocked)
        s.ownPassword && !s.parentPassword ? _noPassword() : _lock(s),
      if (s.ready && c.local && s.unlocked) ...[
        ManagersView(controller: c),
        if (s.ownPassword || s.audit)
          Group(
            children: [
              if (s.ownPassword)
                GuardRow(
                  icon: Icons.password,
                  title: tx('Ebeveyn parolasını değiştir', 'Change parent password'),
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
        title: tx('${c.waitingCount} değişiklik bekliyor', '${c.waitingCount} changes waiting'),
        subtitle: ready
            ? tx('Göndermek için açın.', 'Unlock to send.')
            : tx('Cihaza ulaşılınca bu sayfadan gönderilir.', 'Sent from this page when the device can be reached.'),
      ),
    ],
  );

  Widget? _notice(GuardStatus s) {
    final danger = Theme.of(context).colorScheme.error;
    return switch (s.state) {
      'absent' => GuardRow(
        icon: Icons.shield_outlined,
        title: tx('Güvenlik ağı bu cihazda kurulu değil', 'Network Guard isn\'t installed on this device'),
        subtitle: tx(
          'Siteleri kapatmak için cihaza ayrıca kurulur.',
          'It is installed separately on the device to block sites.',
        ),
      ),
      'stopped' => GuardRow(
        icon: Icons.warning_amber,
        iconColor: danger,
        title: tx('Güvenlik ağı çalışmıyor', 'Network Guard isn\'t running'),
        subtitle: tx(
          'İnternet açık; kurallar uygulanmıyor. Cihazı yeniden başlatmayı deneyin.',
          'The internet is open; the rules aren\'t applied. Try restarting the device.',
        ),
      ),
      'update' => GuardRow(
        icon: Icons.system_update_alt,
        title: tx('Güncelle', 'Update'),
        subtitle: s.updateApp
            ? tx(
                'Cihazdaki Güvenlik ağı daha yeni. Uzaktan Kontrol uygulamasını güncelleyin; bu arada eski kurallar çalışır.',
                'Network Guard on the device is newer. Update the Remote Control app; the old rules keep working meanwhile.',
              )
            : tx(
                'Cihazdaki Güvenlik ağı eski. Onu güncelleyin; bu arada eski kurallar çalışır.',
                'Network Guard on the device is old. Update it; the old rules keep working meanwhile.',
              ),
      ),
      _ => null,
    };
  }

  Widget _problem(String problem) => Group(
    children: [
      GuardRow(
        icon: Icons.warning_amber,
        iconColor: Theme.of(context).colorScheme.error,
        title: problem == 'vpn_permission'
            ? tx('İzin gerekiyor', 'Permission needed')
            : tx('Kurallar uygulanamıyor', 'The rules can\'t be applied'),
        subtitle: problemText(problem),
        end: widget.onSetup != null && (problem == 'vpn_permission' || problem == 'vpn')
            ? TextButton(onPressed: _busy ? null : () => _run(widget.onSetup!), child: Text(tx('İzin ver', 'Allow')))
            : null,
      ),
    ],
  );

  Widget _noPassword() => Group(
    children: [
      GuardRow(
        icon: Icons.password,
        title: tx('Ebeveyn parolası belirlenmemiş', 'No parent password set'),
        subtitle: c.own
            ? tx(
                'Kuralları görmek ve değiştirmek için bu parola sorulur. Cihazı kullanan çocuk bilmemeli.',
                'This password is asked for seeing and changing the rules. The child using the device shouldn\'t know it.',
              )
            : c.local
            ? tx(
                'Yöneticiyi seçmek ve kuralları değiştirmek için bu parola sorulur. Telefonu kullanan çocuk bilmemeli.',
                'This password is asked for choosing the manager and changing the rules. The child using the phone shouldn\'t know it.',
              )
            : tx(
                'Denetlenecek telefonda Uzaktan Kontrol uygulamasını açın; Güvenlik ağı sayfasında parolayı belirleyin.',
                'Open the Remote Control app on the phone to be supervised; set the password on the Network Guard page.',
              ),
        end: c.local || c.own
            ? TextButton(onPressed: _busy ? null : _setPassword, child: Text(tx('Belirle', 'Set')))
            : null,
      ),
    ],
  );

  Future<void> _setPassword() => showDialog<void>(
    context: context,
    builder: (_) => NewPasswordDialog(submit: c.setPassword),
  );

  Widget _auditRow(BuildContext context) => GuardRow(
    icon: Icons.fact_check_outlined,
    title: tx('Denetim günlüğü', 'Audit log'),
    subtitle: tx(
      'Kim, ne zaman, neyi değiştirdi; site adı yazılmaz',
      'Who changed what and when; site names aren\'t recorded',
    ),
    onTap: () => pushGuardPage(context, tx('Denetim günlüğü', 'Audit log'), AuditView(controller: c)),
  );

  Widget _lock(GuardStatus s) {
    final key = _keyReady && s.hasKey;
    return Group(
      children: [
        GuardRow(
          icon: Icons.lock_outline,
          title: c.local
              ? tx(
                  'Yöneticiyi görmek ya da değiştirmek için parola gerekir',
                  'A password is needed to see or change the manager',
                )
              : tx('Kuralları görmek için onay gerekir', 'Approval is needed to see the rules'),
          subtitle: key
              ? tx('Parmak izi ya da parola', 'Fingerprint or password')
              : (s.parentPassword
                    ? tx('Ebeveyn parolası', 'Parent password')
                    : tx('Windows yöneticisinin parolası', 'Password of the Windows administrator')),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              if (key)
                TextButton(
                  onPressed: _busy ? null : () => _unlock(password: true),
                  child: Text(tx('Parola kullan', 'Use password')),
                ),
              FilledButton(onPressed: _busy ? null : _unlock, child: Text(tx('Aç', 'Unlock'))),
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
              title: tx('Kurallar okunamadı', 'The rules couldn\'t be read'),
              subtitle: tx(
                'Cihazdaki kural dosyası bozulmuştu; kuralları yeniden ekleyin.',
                'The rules file on the device was damaged; add the rules again.',
              ),
            ),
          if (s.zoneChanged)
            GuardRow(
              icon: Icons.warning_amber,
              iconColor: scheme.error,
              title: tx('Cihazın saat dilimi değişti', 'The device\'s time zone changed'),
              subtitle: tx(
                'Saat kuralları eski dilimle sürüyor. Yeni dilime geçmek için bir saat kuralını değiştirin.',
                'Hours rules keep using the old time zone. Change an hours rule to switch to the new one.',
              ),
            ),
          if (c.rejected case final e?)
            GuardRow(
              icon: Icons.warning_amber,
              iconColor: scheme.error,
              title: tx('Bekleyen değişiklik yapılamadı', 'The waiting change couldn\'t be made'),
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
                  ? TextButton(onPressed: _busy ? null : () => _run(c.flush), child: Text(tx('Gönder', 'Send')))
                  : null,
            ),
          ),
        ],
      ),
      Group(
        title: tx('İnternet', 'Internet'),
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
              title: tx('Site neden kapalı?', 'Why is a site blocked?'),
              subtitle: tx('Bir adresin şu anki durumu ve nedeni', 'Current state of an address and why'),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => CheckDialog(controller: c),
              ),
            ),
          if (s.features.contains('log'))
            GuardRow(
              icon: Icons.history,
              title: tx('Kapatılan siteler', 'Blocked visits'),
              subtitle: tx('Son 24 saat; açılan siteler kaydedilmez', 'Last 24 hours; opened sites aren\'t recorded'),
              onTap: () => pushGuardPage(context, tx('Kapatılan siteler', 'Blocked visits'), LogView(controller: c)),
            ),
          GuardRow(
            icon: Icons.admin_panel_settings_outlined,
            title: tx('Yönetici', 'Manager'),
            subtitle: s.backup
                ? tx('Bu cihaz yedek yönetici', 'This device is the backup manager')
                : tx('Kuralları bu cihaz gönderiyor', 'This device sends the rules'),
            onTap: () => pushGuardPage(context, tx('Yönetici', 'Manager'), ManagersView(controller: c)),
          ),
          if (s.audit) _auditRow(context),
          if (c.own)
            GuardRow(
              icon: Icons.password,
              title: tx('Ebeveyn parolasını değiştir', 'Change parent password'),
              onTap: _busy ? null : _setPassword,
            ),
          if (_keyReady && !s.hasKey)
            GuardRow(
              icon: Icons.fingerprint,
              title: tx('Parmak iziyle aç', 'Unlock with fingerprint'),
              subtitle: tx(
                'Bundan sonra parola yerine parmak izi ya da ekran kilidi',
                'From now on, fingerprint or screen lock instead of the password',
              ),
              end: TextButton(onPressed: _busy ? null : () => _run(c.addKey), child: Text(tx('Kullan', 'Use'))),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          tx(
            'Yeni kapatılan bir site, açık bir sekmede bir süre daha çalışabilir.',
            'A newly blocked site may keep working for a while in an open tab.',
          ),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
        ),
      ),
    ];
  }

  Future<void> _setMode(GuardMode m) async {
    if (m == GuardMode.closed &&
        !await guardConfirm(
          context,
          title: tx('Bütün siteler kapansın mı?', 'Block all sites?'),
          body: tx(
            'İnternet kullanan programlar da çalışmaz. Uzaktan kontrol aynı ağda çalışmaya devam eder.',
            'Programs that use the internet stop working too. Remote control keeps working on the same network.',
          ),
          yes: tx('Kapat', 'Block'),
        )) {
      return;
    }
    await c.edit(GuardEdit.mode(m));
  }
}
