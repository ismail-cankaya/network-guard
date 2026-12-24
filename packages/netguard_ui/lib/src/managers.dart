import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'link.dart';
import 'model.dart';
import 'widgets.dart';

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

  Future<void> _set(GuardDevice d) async {
    final takeOver = !c.local && d.role == 'backup' && (c.status?.backup ?? false);
    final ok = await guardConfirm(
      context,
      title: '${d.name} yönetici olsun mu?',
      body: takeOver
          ? 'Bugünkü yönetici kuralları artık göremez ve değiştiremez.'
          : c.local
          ? 'Kuralları yalnız o cihaz görür ve değiştirir. Bugünkü kurallar kalır.'
          : 'Görevi ona verince bu cihaz kuralları göremez ve değiştiremez. Bugünkü kurallar kalır.',
      yes: 'Yönetici yap',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Group(
          title: 'Kuralları gönderen cihaz',
          children: [
            if (devices.isEmpty)
              const GuardRow(title: 'Eşleşmiş cihaz yok', subtitle: 'Önce telefonu bu cihazla eşleştirin.'),
            for (final d in devices)
              GuardRow(
                icon: d.role.isEmpty ? Icons.smartphone : Icons.shield_outlined,
                title: d.name,
                subtitle: switch (d.role) {
                  'manager' => 'Yönetici',
                  'backup' => 'Yedek yönetici',
                  _ => null,
                },
                end: switch (d.role) {
                  'manager' => null,
                  // Yedek yalnız görevi devralabilir.
                  'backup' when iAmBackup => TextButton(onPressed: () => _set(d), child: const Text('Görevi devral')),
                  _ when iAmBackup => null,
                  _ => _menu(d, backups),
                },
              ),
          ],
        ),
        if (backups)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Yedek yönetici de kuralları görür, değiştirir ve bildirim alır. Yönetici kaybolursa görevi devralabilir.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
            ),
          ),
      ],
    );
  }

  Widget _menu(GuardDevice d, bool backups) => !backups || !(c.status?.hasManager ?? false)
      ? TextButton(onPressed: () => _set(d), child: const Text('Yönetici yap'))
      : PopupMenuButton<Future<void> Function()>(
          tooltip: '${d.name}: seçenekler',
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            PopupMenuItem(value: () => _set(d), child: const Text('Yönetici yap')),
            if (d.role.isEmpty)
              PopupMenuItem(value: () => _do(() => c.setBackup(d.id)), child: const Text('Yedek yönetici yap'))
            else
              PopupMenuItem(value: () => _do(() => c.removeManager(d.id)), child: const Text('Yedeklikten çıkar')),
          ],
        );

  Future<void> _do(Future<void> Function() f) async {
    if (await guardTry(context, f)) await _load();
  }
}
