import 'package:material_ui/material_ui.dart';

import 'frame.dart';
import 'check.dart';
import 'domain.dart';
import 'link.dart';
import 'model.dart';
import 'presets.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

/// Son 24 saatte kapatılan siteler.
class LogView extends StatefulWidget {
  const LogView({super.key, required this.ui});
  final GuardUi ui;

  @override
  State<LogView> createState() => _LogViewState();
}

class _LogViewState extends State<LogView> {
  List<GuardLogEntry>? _entries;
  GuardException? _error;
  final _allowed = <String>{};

  Future<void> _allow(String site) async {
    final done = tx('${displaySite(site)} izinli', '${displaySite(site)} allowed');
    if (await widget.ui.run(() => widget.ui.c.allow(site), done: done) && mounted) setState(() => _allowed.add(site));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final e = await widget.ui.c.log();
      if (mounted) setState(() => _entries = e);
    } on GuardException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _clear() async {
    if (!await guardConfirm(context, title: tx('Kayıt silinsin mi?', 'Delete the log?'), yes: tx('Sil', 'Delete')) ||
        !mounted)
      return;
    if (await guardTry(context, widget.ui.c.clearLog)) await _load();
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
            tx(
              'Yalnız kapatılan siteler, 24 saat. Bir program da arka planda sormuş olabilir; kayıt, kişinin siteyi açmak istediğini göstermez.',
              'Blocked sites only, 24 hours. A program may also have asked in the background; an entry doesn\'t show that the person wanted to open the site.',
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
          ),
        ),
        Group(
          children: [
            if (entries.isEmpty)
              GuardRow(title: tx('Son 24 saatte kapatılan site yok', 'No sites blocked in the last 24 hours')),
            for (final e in entries)
              GuardRow(
                title: displaySite(e.site),
                subtitle: [
                  ?reasonTexts[e.reason],
                  agoText(e.at, now),
                  if (e.count > 1) tx('${e.count} deneme', '${e.count} attempts'),
                ].join(' · '),
                end: e.reason == 'allowlist'
                    ? TextButton(
                        onPressed: _allowed.contains(e.site) ? null : () => _allow(e.site),
                        child: Text(_allowed.contains(e.site) ? tx('İzinli', 'Allowed') : tx('İzin ver', 'Allow')),
                      )
                    : null,
              ),
          ],
        ),
        if (entries.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(onPressed: _clear, child: Text(tx('Kaydı sil', 'Delete log'))),
          ),
      ],
    );
  }
}

/// Kayıttaki adresin listedeki ya da hazır sitelerdeki adı: m.youtube.com → YouTube.
String logName(GuardList list, String site) {
  for (final s in [...list.sites, for (final p in list.profiles) ...p.sites, ...guardPresets]) {
    if ([s.site, ...s.withSites].any((d) => site == d || site.endsWith('.$d'))) return siteTitle(s);
  }
  return displaySite(site);
}

/// Son 24 saatte en çok denenen üç site; listenin tamamı ve "neden kapalı" buradan açılır.
class LogSummary extends StatefulWidget {
  const LogSummary({super.key, required this.ui});
  final GuardUi ui;

  @override
  State<LogSummary> createState() => _LogSummaryState();
}

class _LogSummaryState extends State<LogSummary> {
  List<GuardLogEntry>? _entries;
  GuardException? _error;
  bool _busy = false;

  Set<String> get _features => widget.ui.c.status?.features ?? const {};
  bool get _log => _features.contains('log');

  @override
  void initState() {
    super.initState();
    if (_log) _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    _busy = true;
    try {
      final e = await widget.ui.c.log();
      if (mounted) {
        setState(() {
          _entries = e;
          _error = null;
        });
      }
    } on GuardException catch (e) {
      if (mounted) setState(() => _error = e);
    }
    _busy = false;
  }

  Future<void> _open() async {
    await widget.ui.page(context, tx('Engellenen denemeler', 'Blocked attempts'), LogView(ui: widget.ui));
    if (mounted) await _load(); // kayıt orada silinebilir
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final counts = <String, int>{};
    for (final e in _entries ?? const <GuardLogEntry>[]) {
      final n = logName(widget.ui.c.list!, e.site);
      counts[n] = (counts[n] ?? 0) + e.count;
    }
    final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).toList();
    final note = _error != null
        ? _error!.message
        : _entries == null
        ? tx('Okunuyor…', 'Loading…')
        : counts.isEmpty
        ? tx('Engellenen deneme yok', 'No blocked attempts')
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_log) ...[
                Semantics(
                  header: true,
                  child: Text(
                    tx('Son 24 saatte engellenen denemeler', 'Blocked attempts in the last 24 hours'),
                    style: text.titleSmall,
                  ),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(note, style: text.bodyMedium?.copyWith(color: muted(context))),
                  ),
                for (final e in top) _Bar(name: e.key, count: e.value, most: top.first.value),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  if (_log)
                    Expanded(
                      child: FilledButton.tonal(onPressed: _open, child: Text(tx('Listeyi aç', 'Open the list'))),
                    ),
                  if (_log && _features.contains('check')) const SizedBox(width: 10),
                  if (_features.contains('check'))
                    Expanded(
                      child: FilledButton.tonal(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => CheckDialog(controller: widget.ui.c),
                        ),
                        child: Text(tx('Neden kapalı?', 'Why blocked?')),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.name, required this.count, required this.most});
  final String name;
  final int count, most;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          SizedBox(width: 96, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                widthFactor: count / most,
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(5)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text('$count', semanticsLabel: tx('$count deneme', '$count attempts')),
        ],
      ),
    ),
  );
}
