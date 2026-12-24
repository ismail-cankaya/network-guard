import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'domain.dart';
import 'link.dart';
import 'model.dart';
import 'texts.dart';
import 'widgets.dart';

/// Son 24 saatte kapatılan siteler.
class LogView extends StatefulWidget {
  const LogView({super.key, required this.controller});
  final GuardController controller;

  @override
  State<LogView> createState() => _LogViewState();
}

class _LogViewState extends State<LogView> {
  List<GuardLogEntry>? _entries;
  GuardException? _error;
  final _allowed = <String>{};

  Future<void> _allow(String site) async {
    if (await guardTry(context, () => widget.controller.allow(site)) && mounted) setState(() => _allowed.add(site));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final e = await widget.controller.log();
      if (mounted) setState(() => _entries = e);
    } on GuardException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _clear() async {
    if (!await guardConfirm(context, title: 'Kayıt silinsin mi?', yes: 'Sil') || !mounted) return;
    if (await guardTry(context, widget.controller.clearLog)) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (entries == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!.message)),
      );
    }
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            'Yalnız kapatılan siteler, 24 saat. Bir program da arka planda sormuş olabilir; kayıt, kişinin siteyi açmak istediğini göstermez.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
          ),
        ),
        Group(
          children: [
            if (entries.isEmpty) const GuardRow(title: 'Son 24 saatte kapatılan site yok'),
            for (final e in entries)
              GuardRow(
                title: displaySite(e.site),
                subtitle: [
                  ?reasonTexts[e.reason],
                  agoText(e.at, now),
                  if (e.count > 1) '${e.count} deneme',
                ].join(' · '),
                end: e.reason == 'allowlist'
                    ? TextButton(
                        onPressed: _allowed.contains(e.site) ? null : () => _allow(e.site),
                        child: Text(_allowed.contains(e.site) ? 'İzinli' : 'İzin ver'),
                      )
                    : null,
              ),
          ],
        ),
        if (entries.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(onPressed: _clear, child: const Text('Kaydı sil')),
          ),
      ],
    );
  }
}
