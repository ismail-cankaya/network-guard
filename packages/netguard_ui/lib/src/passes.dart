import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'duration.dart';
import 'frame.dart';
import 'model.dart';
import 'profiles.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

/// Süreli izin ve yasaklar; süresi dolan kendiliğinden kaybolur.
class PassesGroup extends StatefulWidget {
  const PassesGroup({super.key, required this.ui});
  final GuardUi ui;

  @override
  State<PassesGroup> createState() => _PassesGroupState();
}

class _PassesGroupState extends State<PassesGroup> {
  late final _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.ui.c.list!;
    return Group(
      title: tx('Süreli izin ve yasak', 'Timed passes and blocks'),
      children: [
        for (final p in list.passes(DateTime.now()))
          GuardRow(
            icon: p.allow ? Icons.lock_open : Icons.timer_outlined,
            title: passText(list, p),
            subtitle: [
              if (p.until case final u?)
                tx('Bitiş ${clockText(u.hour, u.minute)}', 'Ends ${clockText(u.hour, u.minute)}')
              else
                tx(
                  '${minutesText(p.minutes)}, cihaza ulaşınca başlar',
                  '${minutesText(p.minutes)}, starts when it reaches the device',
                ),
              if (p.profile.isNotEmpty) profileName(list, p.profile),
            ].join(' · '),
            end: TextButton(
              onPressed: () => widget.ui.edit([GuardEdit.item('passes', p.id, null)]),
              child: Text(tx('Bitir', 'End')),
            ),
          ),
        GuardRow(
          icon: Icons.more_time,
          title: tx('Süreli izin ya da yasak ver', 'Add a timed pass or block'),
          subtitle: tx('Süre dolunca eski kurallara döner', 'Goes back to the previous rules when time is up'),
          onTap: () => givePass(context, widget.ui),
        ),
      ],
    );
  }
}

/// Süreli izin ya da yasak seçtirip gönderir.
Future<void> givePass(BuildContext context, GuardUi ui) async {
  final p = await showGuardSheet<GuardPass>(
    context,
    title: tx('Süreli izin ver', 'Give a timed pass'),
    subtitle: tx('Süre dolunca eski kurallara döner', 'Goes back to the previous rules when time is up'),
    child: PassChoice(list: ui.c.list!),
  );
  if (p != null) await ui.edit([GuardEdit.pass(p)]);
}

/// Ne olacağı, hangi siteler, kimin için; süreye dokununca [GuardPass] ile kapanır.
class PassChoice extends StatefulWidget {
  const PassChoice({super.key, required this.list});
  final GuardList list;

  @override
  State<PassChoice> createState() => _PassChoiceState();
}

class _PassChoiceState extends State<PassChoice> {
  bool _allow = true;

  /// Listede olmayıp burada eklenen siteler.
  final _added = <GuardSite>[];

  /// Boşsa bütün siteler.
  final _picked = <String>{};
  String _profile = '';

  List<GuardSite> get _choices => [...widget.list.sites, ..._added];

  Future<void> _other() async {
    final more = await showDialog<List<GuardSite>>(
      context: context,
      builder: (_) => AddSiteDialog(title: tx('Site seç', 'Choose a site'), taken: {for (final s in _choices) s.site}),
    );
    if (more == null || !mounted) return;
    setState(() {
      _added.addAll(more);
      _picked.addAll(more.map((s) => s.site));
    });
  }

  void _give(int minutes) => Navigator.of(context).pop(
    GuardPass(
      id: newGuardId(),
      allow: _allow,
      sites: {
        for (final s in _choices)
          if (_picked.contains(s.site)) ...[s.site, ...s.withSites],
      }.toList(),
      profile: _profile,
      minutes: minutes,
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget label(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Semantics(
        header: true,
        child: Text(t, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: muted(context))),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(tx('Açık olsun', 'Open'))),
            ButtonSegment(value: false, label: Text(tx('Kapalı olsun', 'Blocked'))),
          ],
          selected: {_allow},
          onSelectionChanged: (v) => setState(() => _allow = v.single),
        ),
        label(tx('Hangi site?', 'Which site?')),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilterChip(
              label: Text(tx('Bütün siteler', 'All sites')),
              selected: _picked.isEmpty,
              onSelected: (_) => setState(_picked.clear),
            ),
            for (final s in _choices)
              FilterChip(
                label: Text(siteTitle(s)),
                selected: _picked.contains(s.site),
                onSelected: (on) => setState(() => on ? _picked.add(s.site) : _picked.remove(s.site)),
              ),
            ActionChip(avatar: const Icon(Icons.add), label: Text(tx('Başka site', 'Another site')), onPressed: _other),
          ],
        ),
        if (widget.list.profiles.isNotEmpty) ...[
          label(tx('Kimin için?', 'For whom?')),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (id, name) in [
                ('', tx('Herkes', 'Everyone')),
                for (final p in widget.list.profiles) (p.id, p.name),
              ])
                ChoiceChip(
                  label: Text(name),
                  selected: _profile == id,
                  onSelected: (_) => setState(() => _profile = id),
                ),
            ],
          ),
        ],
        label(tx('Ne kadar?', 'How long?')),
        DurationChoice(
          onPicked: _give,
          give: (time) => _allow ? tx('$time açık', 'Open for $time') : tx('$time kapalı', 'Blocked for $time'),
        ),
      ],
    );
  }
}
