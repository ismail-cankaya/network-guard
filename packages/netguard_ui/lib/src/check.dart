import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'domain.dart';
import 'link.dart';
import 'model.dart';
import 'profiles.dart';
import 'texts.dart';

String checkText(GuardList list, GuardCheck c) {
  String site(List<GuardSite> all) => all.any((s) => s.site == c.rule) ? displaySite(c.rule) : '';
  final schedule = list.schedules.where((s) => s.id == c.rule).firstOrNull;
  final named = schedule?.name ?? '';
  final when = schedule == null
      ? ''
      : '${named.isEmpty ? '' : '$named: '}${daysText(schedule.days)}, ${hoursText(schedule.from, schedule.to)}';
  final owner = list.profiles.where((p) => site(p.sites).isNotEmpty && site(list.sites).isEmpty).firstOrNull;
  return switch ((c.reason, c.block)) {
    ('system', _) => 'Açık: sistemin çalışması için gerekli bir adres, kapatılamaz.',
    ('site', true) =>
      'Kapalı: ${displaySite(c.rule)} yasaklı${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
    ('site', false) =>
      'Açık: ${displaySite(c.rule)} izinli${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
    ('closed', _) => 'Kapalı: “Siteler kapalı” kipi seçili.',
    ('allowlist', _) => 'Kapalı: “Yalnız izinliler” kipi seçili ve site izinli değil.',
    ('schedule', true) => 'Kapalı: saat kuralı. $when',
    ('schedule', false) => 'Açık: saat kuralı. $when',
    ('dns', _) => 'Kapalı: şifreli DNS sunucusu; tarayıcılar bununla kuralları aşabilir.',
    ('vpn', _) => 'Kapalı: VPN sağlayıcısı ya da vekil sitesi (Aşma önlemleri).',
    ('pass', true) => 'Kapalı: süreli yasak var.',
    ('pass', false) => 'Açık: süreli izin var.',
    (_, true) => 'Kapalı.',
    _ => 'Açık: hiçbir kural bu siteyi kapatmıyor.',
  };
}

/// "Bu site neden kapalı": cihaz şu an ne karar veriyor.
class CheckDialog extends StatefulWidget {
  const CheckDialog({super.key, required this.controller});
  final GuardController controller;

  @override
  State<CheckDialog> createState() => _CheckDialogState();
}

class _CheckDialogState extends State<CheckDialog> {
  final _text = TextEditingController();
  String? _result, _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final site = normalizeSite(_text.text);
    if (site == null) return setState(() => _error = 'Site adresi yazın; örneğin ornek.com');
    try {
      final c = await widget.controller.check(site);
      final list = widget.controller.list;
      if (mounted && list != null) setState(() => _result = checkText(list, c));
    } on GuardException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Site neden kapalı?'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(labelText: 'Site adresi', errorText: _error, errorMaxLines: 3),
          onChanged: (_) => setState(() => _result = _error = null),
          onSubmitted: (_) => _ask(),
        ),
        if (_result case final r?)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Semantics(liveRegion: true, child: Text(r)),
          ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Kapat')),
      FilledButton(onPressed: _text.text.trim().isEmpty ? null : _ask, child: const Text('Bak')),
    ],
  );
}
