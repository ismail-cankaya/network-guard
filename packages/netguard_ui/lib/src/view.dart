import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'audit.dart';
import 'controller.dart';
import 'frame.dart';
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

/// Bir cihazın Güvenlik ağı sayfası. Kaydırma, başlık ve ilk sayfadaki cihaz çubuğu uygulamanındır.
class GuardView extends StatefulWidget {
  const GuardView({
    super.key,
    required this.controller,
    this.peers,
    this.onSetup,
    this.installer,
    this.name = '',
    this.bar,
    this.onRetry,
  });
  final GuardController controller;

  /// Cihazın adı; değişikliğin nereye gittiği bununla yazılır. Boşsa yazılmaz.
  final String name;

  /// Alt sayfaların üstünde duran, yönetilen cihazı gösteren çubuk.
  final Widget? bar;

  /// Bağlantı yokken yeniden denemek; yoksa yalnız durum yeniden sorulur.
  final VoidCallback? onRetry;

  /// Verilirse kurallar öteki cihazlarla ortak olabilir.
  final GuardPeers? peers;

  /// Cihazın başında motorun izin ekranını açar (Android).
  final Future<void> Function()? onSetup;

  /// Cihazın başında motoru kurar ve günceller.
  final GuardInstaller? installer;

  @override
  State<GuardView> createState() => _GuardViewState();
}

/// Kuralların başlıkları.
enum _Tab { home, sites, time, people, manage }

class _GuardViewState extends State<GuardView> implements GuardUi {
  _Tab _tab = _Tab.home;
  bool _busy = false;
  bool _keyReady = false;

  @override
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

  @override
  Future<bool> run(Future<void> Function() f, {String? done}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var ok = false;
    String? text;
    try {
      await f();
      ok = true;
      text = done;
    } on GuardException catch (e) {
      text = done != null && e.later ? '${tx('$done, bekliyor', '$done, waiting')}. ${e.message}' : e.message;
    }
    if (!mounted) return ok;
    setState(() => _busy = false);
    if (text != null) {
      final messenger = ScaffoldMessenger.maybeOf(context)?..hideCurrentSnackBar();
      messenger?.showSnackBar(SnackBar(content: Text(widget.name.isEmpty ? text : '${widget.name}: $text')));
    }
    return ok;
  }

  Future<void> _run(Future<void> Function() f) => run(f);

  @override
  Future<bool> edit(List<GuardEdit> edits) => run(() => c.editAll(edits), done: editsText(c.list, edits));

  @override
  Future<void> page(BuildContext context, String title, Widget child) =>
      pushGuardPage(context, title, child, bar: widget.bar);

  Future<void> _unlock({bool password = false}) => _run(() => _openLock(c, password: password));

  Future<void> _openLock(GuardController c, {bool password = false}) async {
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
      final e = c.error;
      if (e == null) {
        return const [
          Center(
            child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
          ),
        ];
      }
      return [
        _Empty(
          icon: Icons.power_settings_new,
          title: tx('Cihaza ulaşılamıyor', 'Can\'t reach the device'),
          body:
              '${e.message}\n${tx('Kurallar cihaz bağlanınca görünür. Yaptığınız değişiklikler burada bekler, bağlanınca gider.', 'The rules appear when the device connects. Changes you made wait here and are sent then.')}',
          action: FilledButton(onPressed: widget.onRetry ?? c.refresh, child: Text(tx('Yeniden dene', 'Try again'))),
        ),
        GuardPending(c),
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
      if (c.waiting && !s.unlocked) ...[_waiting(s.ready), GuardPending(c)],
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
    onTap: () => page(context, tx('Denetim günlüğü', 'Audit log'), AuditView(controller: c)),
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

  List<_Tab> _tabs(GuardStatus s) => [
    _Tab.home,
    _Tab.sites,
    if (s.features.contains('passes') || s.features.contains('schedules')) _Tab.time,
    if (s.features.contains('profiles')) _Tab.people,
    _Tab.manage,
  ];

  static String _title(_Tab t) => switch (t) {
    _Tab.home => tx('Özet', 'Summary'),
    _Tab.sites => tx('Siteler', 'Sites'),
    _Tab.time => tx('Zaman', 'Time'),
    _Tab.people => tx('Kişiler', 'People'),
    _Tab.manage => tx('Koruma ve yönetim', 'Protection and management'),
  };

  List<Widget> _rules(BuildContext context, GuardStatus s) {
    final list = c.list;
    if (list == null) {
      return const [
        Center(
          child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
        ),
      ];
    }
    return [
      LayoutBuilder(
        builder: (context, box) {
          final tabs = _tabs(s);
          final wide = box.maxWidth >= guardWide;
          final tab = wide && tabs.contains(_tab) ? _tab : _Tab.home;
          final (left, right) = _content(context, s, list, tab, wide ? (t) => setState(() => _tab = t) : _open);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                GuardTabs(
                  titles: [for (final t in tabs) _title(t)],
                  selected: tabs.indexOf(tab),
                  onSelected: (i) => setState(() => _tab = tabs[i]),
                ),
              GuardColumns(left: left, right: right),
              if (!wide)
                GuardTiles([
                  for (final t in tabs.skip(1))
                    GuardTile(icon: _icon(t), title: _title(t), subtitle: _hint(s, list, t), onTap: () => _open(t)),
                ]),
            ],
          );
        },
      ),
    ];
  }

  /// Telefonda başlığın kendi sayfası.
  void _open(_Tab t) => page(
    context,
    _title(t),
    ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final s = c.status, list = c.list;
        if (s == null || list == null) {
          return Group(
            children: [
              GuardRow(
                icon: Icons.lock_outline,
                title: tx('Kurallar kapandı', 'The rules were closed'),
                subtitle: tx('Geri dönüp yeniden açın.', 'Go back and unlock again.'),
              ),
            ],
          );
        }
        final (left, right) = _content(context, s, list, t, (t) {
          Navigator.of(context).pop();
          _open(t);
        });
        return GuardColumns(left: left, right: right);
      },
    ),
  );

  static IconData _icon(_Tab t) => switch (t) {
    _Tab.home => Icons.shield_outlined,
    _Tab.sites => Icons.public,
    _Tab.time => Icons.schedule,
    _Tab.people => Icons.group_outlined,
    _Tab.manage => Icons.tune,
  };

  String _hint(GuardStatus s, GuardList list, _Tab t) => switch (t) {
    _Tab.home => '',
    _Tab.sites => () {
      final block = list.sites.where((s) => s.block).length, allow = list.sites.length - block;
      return tx('$block yasaklı, $allow izinli', '$block blocked, $allow allowed');
    }(),
    _Tab.time =>
      list.passes(DateTime.now()).isNotEmpty
          ? tx('Süreli kural sürüyor', 'A timed rule is running')
          : tx('${list.schedules.length} saat kuralı', '${list.schedules.length} hours rules'),
    _Tab.people => tx('${list.profiles.length} kişiye özel kural', 'Separate rules for ${list.profiles.length}'),
    _Tab.manage => tx('Önlemler, yönetici', 'Protection, manager'),
  };

  /// Başlığın içeriği; geniş yerde sol ve sağ sütun, dar yerde alt alta. [go] başka başlığı açar.
  (List<Widget>, List<Widget>) _content(
    BuildContext context,
    GuardStatus s,
    GuardList list,
    _Tab t,
    ValueChanged<_Tab> go,
  ) {
    final has = s.features.contains;
    final warnings = _warnings(context, s);
    final notice = [
      if (t != _Tab.home && (warnings.isNotEmpty || c.delivery != GuardDelivery.applied))
        Group(children: [...warnings, _delivery(context)]),
    ];
    return switch (t) {
      _Tab.home => (
        [
          Group(children: [...warnings, _state(context, list), _delivery(context)]),
          _quick(list, passes: has('passes')),
          GuardPending(c),
        ],
        [if (has('log') || has('check')) LogSummary(ui: this)],
      ),
      _Tab.sites => (
        [...notice, _modes(s, list)],
        [
          SitesView(ui: this),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              tx(
                'Yeni kapatılan bir site, açık bir sekmede bir süre daha çalışabilir.',
                'A newly blocked site may keep working for a while in an open tab.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
            ),
          ),
        ],
      ),
      _Tab.time => (
        [...notice, if (has('passes')) PassesGroup(ui: this)],
        [if (has('schedules')) SchedulesGroup(ui: this)],
      ),
      _Tab.people => ([...notice, ProfilesGroup(ui: this, onEveryone: () => go(_Tab.sites))], const []),
      _Tab.manage => (
        [
          ...notice,
          if (has('protect')) ProtectGroup(ui: this),
          if (_share case final h? when h.peers.others.isNotEmpty)
            SharedGroup(share: h, unlock: (x) => _run(() => _openLock(x))),
        ],
        [_management(context, s)],
      ),
    };
  }

  /// Hangi kip, ne kadar kapalı.
  Widget _state(BuildContext context, GuardList list) {
    final text = Theme.of(context).textTheme;
    final pass = list.passes(DateTime.now()).firstOrNull;
    final blocked = list.sites.where((s) => s.block).length;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(Icons.shield_outlined, color: Theme.of(context).colorScheme.onSecondaryContainer),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(modeTitles[list.mode]!, style: text.titleLarge),
                  const SizedBox(height: 2),
                  Text(
                    pass != null
                        ? tx('Süreli kural: ${passText(list, pass)}', 'Timed rule: ${passText(list, pass)}')
                        : list.mode == GuardMode.list
                        ? tx('$blocked site yasaklı', '$blocked sites blocked')
                        : modeHints[list.mode]!,
                    style: text.bodyMedium?.copyWith(color: muted(context)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quick(GuardList list, {required bool passes}) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Row(
      children: [
        if (passes) ...[
          Expanded(
            child: FilledButton.icon(
              onPressed: _busy ? null : () => givePass(context, this),
              icon: const Icon(Icons.schedule),
              label: Text(tx('Süreli izin ver', 'Give a timed pass'), textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: _busy ? null : _block,
            icon: const Icon(Icons.add),
            label: Text(tx('Site yasakla', 'Block a site'), textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  );

  Future<void> _block() async {
    final added = await pickSites(context, block: true, taken: c.list!.sites);
    if (added.isNotEmpty) await edit([for (final s in added) GuardEdit.site(s)]);
  }

  List<Widget> _warnings(BuildContext context, GuardStatus s) {
    final danger = Theme.of(context).colorScheme.error;
    return [
      if (s.rulesLost)
        GuardRow(
          icon: Icons.warning_amber,
          iconColor: danger,
          title: tx('Kurallar okunamadı', 'The rules couldn\'t be read'),
          subtitle: tx(
            'Cihazdaki kural dosyası bozulmuştu; kuralları yeniden ekleyin.',
            'The rules file on the device was damaged; add the rules again.',
          ),
        ),
      if (s.zoneChanged)
        GuardRow(
          icon: Icons.warning_amber,
          iconColor: danger,
          title: tx('Cihazın saat dilimi değişti', 'The device\'s time zone changed'),
          subtitle: tx(
            'Saat kuralları eski dilimle sürüyor. Yeni dilime geçmek için bir saat kuralını değiştirin.',
            'Hours rules keep using the old time zone. Change an hours rule to switch to the new one.',
          ),
        ),
      if (c.rejected case final e?)
        GuardRow(
          icon: Icons.warning_amber,
          iconColor: danger,
          title: tx('Bekleyen değişiklik yapılamadı', 'The waiting change couldn\'t be made'),
          subtitle: e.message,
        ),
    ];
  }

  /// Son değişikliğin nerede olduğu.
  Widget _delivery(BuildContext context) {
    final d = c.delivery;
    return Semantics(
      liveRegion: true,
      child: GuardRow(
        icon: switch (d) {
          GuardDelivery.pending => Icons.schedule,
          GuardDelivery.sent => Icons.send_outlined,
          GuardDelivery.applied => Icons.check_circle_outline,
        },
        iconColor: d == GuardDelivery.sent && c.health.problem != null ? Theme.of(context).colorScheme.error : null,
        title: deliveryTitles[d]!,
        subtitle: deliveryHint(d, c.health),
        end: d == GuardDelivery.pending
            ? TextButton(onPressed: () => _run(c.flush), child: Text(tx('Gönder', 'Send')))
            : null,
      ),
    );
  }

  Widget _modes(GuardStatus s, GuardList list) => Group(
    title: tx('İnternet nasıl çalışsın?', 'How should the internet work?'),
    children: [
      RadioGroup<GuardMode>(
        groupValue: list.mode,
        onChanged: (m) {
          if (m != null && m != list.mode) _setMode(m);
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
  );

  Widget _management(BuildContext context, GuardStatus s) => Group(
    title: tx('Yönetim', 'Management'),
    children: [
      GuardRow(
        icon: Icons.admin_panel_settings_outlined,
        title: tx('Yönetici ve yedek', 'Manager and backup'),
        subtitle: s.backup
            ? tx('Bu cihaz yedek yönetici', 'This device is the backup manager')
            : tx('Kuralları bu cihaz gönderiyor', 'This device sends the rules'),
        onTap: () => page(context, tx('Yönetici ve yedek', 'Manager and backup'), ManagersView(controller: c)),
      ),
      if (s.audit) _auditRow(context),
      if (c.own)
        GuardRow(
          icon: Icons.password,
          title: tx('Ebeveyn parolasını değiştir', 'Change parent password'),
          onTap: _setPassword,
        ),
      if (_keyReady && !s.hasKey)
        GuardRow(
          icon: Icons.fingerprint,
          title: tx('Parmak iziyle aç', 'Unlock with fingerprint'),
          subtitle: tx(
            'Bundan sonra parola yerine parmak izi ya da ekran kilidi',
            'From now on, fingerprint or screen lock instead of the password',
          ),
          end: TextButton(onPressed: () => _run(c.addKey), child: Text(tx('Kullan', 'Use'))),
        ),
    ],
  );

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
    await edit([GuardEdit.mode(m)]);
  }
}

/// Kuralların gösterilemediği durum.
class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body, required this.action});
  final IconData icon;
  final String title, body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: Column(
            children: [
              Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 14),
              Text(title, style: text.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                body,
                style: text.bodyMedium?.copyWith(color: muted(context)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              action,
            ],
          ),
        ),
      ),
    );
  }
}
