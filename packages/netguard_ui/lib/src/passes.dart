import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'model.dart';
import 'profiles.dart';
import 'schedules.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

/// Süreli izin ve yasaklar; süresi dolan kendiliğinden kaybolur.
class PassesGroup extends StatefulWidget {
  const PassesGroup({super.key, required this.controller, required this.onRun});
  final GuardController controller;
  final Future<void> Function(Future<void> Function()) onRun;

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
    final list = widget.controller.list!;
    return Group(
      title: tx('Süreli izin', 'Timed pass'),
      children: [
        for (final p in list.passes(DateTime.now()))
          GuardRow(
            icon: p.allow ? Icons.lock_open : Icons.timer_outlined,
            title:
                '${p.sites.isEmpty ? tx('Bütün siteler', 'All sites') : sitesText(list, p.sites)} ${p.allow ? tx('açık', 'open') : tx('kapalı', 'blocked')}',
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
              onPressed: () => widget.onRun(() => widget.controller.edit(GuardEdit.item('passes', p.id, null))),
              child: Text(tx('Bitir', 'End')),
            ),
          ),
        GuardRow(
          icon: Icons.more_time,
          title: tx('Süreli izin ya da yasak ver', 'Add a timed pass or block'),
          subtitle: tx('Süre dolunca eski kurallara döner', 'Goes back to the previous rules when time is up'),
          onTap: () => pushGuardPage(
            context,
            tx('Süreli izin', 'Timed pass'),
            PassEditor(list: list, onSave: (p) => widget.onRun(() => widget.controller.edit(GuardEdit.pass(p)))),
          ),
        ),
      ],
    );
  }
}

class PassEditor extends StatefulWidget {
  const PassEditor({super.key, required this.list, required this.onSave});
  final GuardList list;
  final Future<void> Function(GuardPass p) onSave;

  @override
  State<PassEditor> createState() => _PassEditorState();
}

class _PassEditorState extends State<PassEditor> {
  bool _allow = true, _all = true;
  int _minutes = 30;
  List<String> _sites = const [];
  String _profile = '';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Group(
        title: tx('Ne olsun', 'What happens'),
        children: [
          RadioGroup<bool>(
            groupValue: _allow,
            onChanged: (v) => setState(() => _allow = v!),
            child: Column(
              children: [
                RadioListTile<bool>(value: true, title: Text(tx('Açık olsun', 'Open'))),
                RadioListTile<bool>(value: false, title: Text(tx('Kapalı olsun', 'Blocked'))),
              ],
            ),
          ),
        ],
      ),
      Group(
        title: tx('Hangi siteler', 'Which sites'),
        children: [
          RadioGroup<bool>(
            groupValue: _all,
            onChanged: (v) => setState(() => _all = v!),
            child: Column(
              children: [
                RadioListTile<bool>(value: true, title: Text(tx('Bütün siteler', 'All sites'))),
                RadioListTile<bool>(value: false, title: Text(tx('Seçilen siteler', 'Selected sites'))),
              ],
            ),
          ),
          if (!_all) SitePicker(list: widget.list, sites: _sites, onChanged: (v) => setState(() => _sites = v)),
        ],
      ),
      Group(
        title: tx('Ne kadar', 'How long'),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in const [15, 30, 60, 120, 240])
                  ChoiceChip(
                    label: Text(minutesText(m)),
                    selected: _minutes == m,
                    onSelected: (_) => setState(() => _minutes = m),
                  ),
              ],
            ),
          ),
        ],
      ),
      if (widget.list.profiles.isNotEmpty)
        WhoGroup(list: widget.list, value: _profile, onChanged: (v) => setState(() => _profile = v)),
      EditorButtons(
        onSave: !_all && _sites.isEmpty
            ? null
            : () {
                Navigator.of(context).pop();
                widget.onSave(
                  GuardPass(
                    id: newGuardId(),
                    allow: _allow,
                    sites: _all ? const [] : _sites,
                    profile: _profile,
                    minutes: _minutes,
                  ),
                );
              },
      ),
    ],
  );
}
