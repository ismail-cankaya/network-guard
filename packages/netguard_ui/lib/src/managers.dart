import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'link.dart';
import 'model.dart';
import 'widgets.dart';
import 'language.dart';

/// Yöneticiyi seçme ve görevi devretme.
class ManagersView extends StatefulWidget {
  const ManagersView({super.key, required this.controller});
  final GuardController controller;

  @override
  State<ManagersView> createState() => _ManagersViewState();
}

class _ManagersViewState extends State<ManagersView> {
  GuardController get c => widget.controller;
  List<GuardDevice>? _devices;
  GuardException? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await c.devices();
      if (mounted) {
        setState(() {
          _devices = d;
          _error = null;
        });
      }
    } on GuardException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Kendi uygulaması görevi bırakır: yönetici Uzaktan Kontrol'den seçilebilir.
  Future<void> _release() async {
    final ok = await guardConfirm(
      context,
      title: tx('Yönetim bırakılsın mı?', 'Release management?'),
      body: tx(
        'Kurallar kalır. Yeni yönetici, Uzaktan Kontrol’ün Güvenlik ağı sayfasından ya da yeniden buradan seçilir.',
        'The rules stay. The new manager is chosen on the Network Guard page of Remote Control, or here again.',
      ),
      yes: tx('Bırak', 'Release'),
    );
    if (!ok || !mounted) return;
    final me = _devices!.firstWhere((d) => d.role == 'manager');
    if (await guardTry(context, () => c.removeManager(me.id)) && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _set(GuardDevice d) async {
    final takeOver = !c.local && d.role == 'backup' && (c.status?.backup ?? false);
    final ok = await guardConfirm(
      context,
      title: tx('${d.name} yönetici olsun mu?', 'Make ${d.name} the manager?'),
      body: takeOver
          ? tx(
              'Bugünkü yönetici kuralları artık göremez ve değiştiremez.',
              'The current manager will no longer be able to see or change the rules.',
            )
          : c.local
          ? tx(
              'Kuralları yalnız o cihaz görür ve değiştirir. Bugünkü kurallar kalır.',
              'Only that device sees and changes the rules. The current rules stay.',
            )
          : tx(
              'Görevi ona verince bu cihaz kuralları göremez ve değiştiremez. Bugünkü kurallar kalır.',
              'Once you hand it over, this device can\'t see or change the rules. The current rules stay.',
            ),
      yes: tx('Yönetici yap', 'Make manager'),
    );
    if (!ok || !mounted) return;
    if (await guardTry(context, () => c.setManager(d.id)) && mounted) {
      if (c.local || takeOver) {
        await _load();
      } else {
        Navigator.of(context).maybePop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    if (devices == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!.message)),
      );
    }
    final s = c.status;
    final backups = s?.features.contains('backup') ?? false;
    final iAmBackup = !c.local && (s?.backup ?? false);
    // Görevi kendi uygulaması bırakır; köprünün parolası yetmez.
    final byApp = !c.own && devices.any((d) => d.id == 'app' && d.role == 'manager');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Group(
          title: tx('Kuralları gönderen cihaz', 'Device that sends the rules'),
          children: [
            if (devices.isEmpty)
              GuardRow(
                title: tx('Eşleşmiş cihaz yok', 'No paired devices'),
                subtitle: tx('Önce telefonu bu cihazla eşleştirin.', 'Pair the phone with this device first.'),
              ),
            for (final d in devices)
              GuardRow(
                icon: d.role.isEmpty ? Icons.smartphone : Icons.shield_outlined,
                title: d.name,
                subtitle: switch (d.role) {
                  'manager' => tx('Yönetici', 'Manager'),
                  'backup' => tx('Yedek yönetici', 'Backup manager'),
                  _ => null,
                },
                end: switch (d.role) {
                  'manager' =>
                    c.own && (c.status?.manager ?? false)
                        ? TextButton(onPressed: _release, child: Text(tx('Bırak', 'Release')))
                        : null,
                  // Yedek yalnız görevi devralabilir.
                  'backup' when iAmBackup => TextButton(
                    onPressed: () => _set(d),
                    child: Text(tx('Görevi devral', 'Take over')),
                  ),
                  _ when iAmBackup || byApp => null,
                  _ => _menu(d, backups),
                },
              ),
          ],
        ),
        if (byApp)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              tx(
                'Kuralları cihazdaki Güvenlik ağı uygulaması yönetiyor. Yöneticiyi oradan değiştirin ya da orada “Bırak” deyin.',
                'The Network Guard app on the device manages the rules. Change the manager there, or press “Release” there.',
              ),
            ),
          ),
        if (backups && !byApp)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              tx(
                'Yedek yönetici de kuralları görür, değiştirir ve bildirim alır. Yönetici kaybolursa görevi devralabilir.',
                'The backup manager also sees and changes the rules and gets notifications. If the manager is lost, it can take over.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
            ),
          ),
      ],
    );
  }

  Widget _menu(GuardDevice d, bool backups) => !backups || !(c.status?.hasManager ?? false)
      ? TextButton(onPressed: () => _set(d), child: Text(tx('Yönetici yap', 'Make manager')))
      : PopupMenuButton<Future<void> Function()>(
          tooltip: tx('${d.name}: seçenekler', '${d.name}: options'),
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            PopupMenuItem(value: () => _set(d), child: Text(tx('Yönetici yap', 'Make manager'))),
            if (d.role.isEmpty)
              PopupMenuItem(
                value: () => _do(() => c.setBackup(d.id)),
                child: Text(tx('Yedek yönetici yap', 'Make backup manager')),
              )
            else
              PopupMenuItem(
                value: () => _do(() => c.removeManager(d.id)),
                child: Text(tx('Yedeklikten çıkar', 'Remove as backup')),
              ),
          ],
        );

  Future<void> _do(Future<void> Function() f) async {
    if (await guardTry(context, f)) await _load();
  }
}
