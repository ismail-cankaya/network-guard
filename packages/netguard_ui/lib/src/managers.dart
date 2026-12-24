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
    final ok = await guardConfirm(
      context,
      title: '${d.name} yönetici olsun mu?',
      body: c.local
          ? 'Kuralları yalnız o cihaz görür ve değiştirir. Bugünkü kurallar kalır.'
          : 'Görevi ona verince bu cihaz kuralları göremez ve değiştiremez. Bugünkü kurallar kalır.',
      yes: 'Yönetici yap',
    );
    if (!ok || !mounted) return;
    if (await guardTry(context, () => c.setManager(d.id)) && mounted) {
      if (c.local) {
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
    return Group(
      title: 'Kuralları gönderen cihaz',
      children: [
        if (devices.isEmpty)
          const GuardRow(title: 'Eşleşmiş cihaz yok', subtitle: 'Önce telefonu bu cihazla eşleştirin.'),
        for (final d in devices)
          GuardRow(
            icon: d.role.isEmpty ? Icons.smartphone : Icons.shield_outlined,
            title: d.name,
            subtitle: d.role.isEmpty ? null : 'Yönetici',
            end: d.role.isEmpty ? TextButton(onPressed: () => _set(d), child: const Text('Yönetici yap')) : null,
          ),
      ],
    );
  }
}
