import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'domain.dart';
import 'link.dart';
import 'model.dart';
import 'profiles.dart';
import 'texts.dart';
import 'language.dart';

String checkText(GuardList list, GuardCheck c) {
  String site(List<GuardSite> all) => all.any((s) => s.site == c.rule) ? displaySite(c.rule) : '';
  final schedule = list.schedules.where((s) => s.id == c.rule).firstOrNull;
  final named = schedule?.name ?? '';
  final when = schedule == null
      ? ''
      : '${named.isEmpty ? '' : '$named: '}${daysText(schedule.days)}, ${hoursText(schedule.from, schedule.to)}';
  final owner = list.profiles.where((p) => site(p.sites).isNotEmpty && site(list.sites).isEmpty).firstOrNull;
  return switch ((c.reason, c.block)) {
    ('system', _) => tx(
      'Açık: sistemin çalışması için gerekli bir adres, kapatılamaz.',
      'Open: the system needs this address to work, it can\'t be blocked.',
    ),
    ('site', true) => tx(
      'Kapalı: ${displaySite(c.rule)} yasaklı${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
      'Blocked: ${displaySite(c.rule)} is on the blocked list${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
    ),
    ('site', false) => tx(
      'Açık: ${displaySite(c.rule)} izinli${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
      'Open: ${displaySite(c.rule)} is allowed${owner == null ? '' : ' (${profileName(list, owner.id)})'}.',
    ),
    ('closed', _) => tx('Kapalı: “Bütün siteler kapalı” seçili.', 'Blocked: “All sites blocked” is selected.'),
    ('allowlist', _) => tx(
      'Kapalı: “Yalnız izinliler” seçili ve site izinli değil.',
      'Blocked: “Allowed only” is selected and the site isn\'t allowed.',
    ),
    ('schedule', true) => tx('Kapalı: saat kuralı. $when', 'Blocked: hours rule. $when'),
    ('schedule', false) => tx('Açık: saat kuralı. $when', 'Open: hours rule. $when'),
    ('dns', _) => tx(
      'Kapalı: şifreli DNS sunucusu; tarayıcılar bununla kuralları aşabilir.',
      'Blocked: encrypted DNS server; browsers could use it to get around the rules.',
    ),
    ('vpn', _) => tx(
      'Kapalı: VPN sağlayıcısı ya da vekil sitesi (Koruma ve yönetim).',
      'Blocked: VPN provider or proxy site (Protection and management).',
    ),
    ('pass', true) => tx('Kapalı: süreli yasak var.', 'Blocked: there is a timed block.'),
    ('pass', false) => tx('Açık: süreli izin var.', 'Open: there is a timed pass.'),
    (_, true) => tx('Kapalı.', 'Blocked.'),
    _ => tx('Açık: hiçbir kural bu siteyi kapatmıyor.', 'Open: no rule blocks this site.'),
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
    if (site == null)
      return setState(
        () => _error = tx('Site adresi yazın; örneğin ornek.com', 'Enter a site address, for example example.com'),
      );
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
    title: Text(tx('Site neden kapalı?', 'Why is a site blocked?')),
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
          decoration: InputDecoration(
            labelText: tx('Site adresi', 'Site address'),
            errorText: _error,
            errorMaxLines: 3,
          ),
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
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Kapat', 'Close'))),
      FilledButton(onPressed: _text.text.trim().isEmpty ? null : _ask, child: Text(tx('Bak', 'Check'))),
    ],
  );
}
