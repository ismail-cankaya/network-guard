import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'model.dart';
import 'profiles.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';

const _actions = {'closed': 'Bütün siteler kapalı', 'block': 'Seçilen siteler kapalı', 'allow': 'Seçilen siteler açık'};

/// Haftalık saat kuralları.
class SchedulesGroup extends StatelessWidget {
  const SchedulesGroup({super.key, required this.controller, required this.onRun});
  final GuardController controller;
  final Future<void> Function(Future<void> Function()) onRun;

  @override
  Widget build(BuildContext context) {
    final list = controller.list!;
    return Group(
      title: 'Saatler',
      children: [
        for (final s in list.schedules)
          GuardRow(
            icon: Icons.schedule,
            title: s.name.isNotEmpty ? s.name : (s.action == 'closed' ? _actions['closed']! : sitesText(list, s.sites)),
            subtitle: [
              '${daysText(s.days)}, ${hoursText(s.from, s.to)}',
              if (s.name.isNotEmpty || s.action != 'closed')
                s.action == 'closed'
                    ? _actions['closed']!
                    : '${s.name.isEmpty ? '' : '${sitesText(list, s.sites)} '}${s.action == 'block' ? 'kapalı' : 'açık'}',
              if (s.profile.isNotEmpty) profileName(list, s.profile),
            ].join(' · '),
            onTap: () => _open(context, s),
          ),
        GuardRow(icon: Icons.add, title: 'Saat ekle', onTap: () => _open(context, null)),
      ],
    );
  }

  Future<void> _open(BuildContext context, GuardSchedule? s) => pushGuardPage(
    context,
    s == null ? 'Saat ekle' : 'Saat kuralı',
    ScheduleEditor(
      list: controller.list!,
      schedule: s,
      onSave: (v) => onRun(() => controller.edit(GuardEdit.schedule(v))),
      onRemove: s == null ? null : () => onRun(() => controller.edit(GuardEdit.item('schedules', s.id, null))),
    ),
  );
}

class ScheduleEditor extends StatefulWidget {
  const ScheduleEditor({super.key, required this.list, required this.schedule, required this.onSave, this.onRemove});
  final GuardList list;
  final GuardSchedule? schedule;
  final Future<void> Function(GuardSchedule s) onSave;
  final Future<void> Function()? onRemove;

  @override
  State<ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<ScheduleEditor> {
  late final _name = TextEditingController(text: widget.schedule?.name);
  late final _days = {
    ...widget.schedule?.days ?? const [1, 2, 3, 4, 5],
  };
  late String _from = widget.schedule?.from ?? '22:00';
  late String _to = widget.schedule?.to ?? '07:00';
  late String _action = widget.schedule?.action ?? 'closed';
  late List<String> _sites = widget.schedule?.sites ?? const [];
  late String _profile = widget.schedule?.profile ?? '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick(String now, ValueChanged<String> set) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(now.substring(0, 2)), minute: int.parse(now.substring(3))),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t != null) setState(() => set(clockText(t.hour, t.minute)));
  }

  void _done(Future<void> Function() f) {
    Navigator.of(context).pop();
    f();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _days.isNotEmpty && (_action == 'closed' || _sites.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Ad (isteğe bağlı)', hintText: 'Uyku saati'),
        ),
        const SizedBox(height: 12),
        Group(
          title: 'Ne zaman',
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(dayName(d)),
                      selected: _days.contains(d),
                      onSelected: (on) => setState(() => on ? _days.add(d) : _days.remove(d)),
                    ),
                ],
              ),
            ),
            GuardRow(
              title: 'Başlangıç',
              end: TextButton(onPressed: () => _pick(_from, (v) => _from = v), child: Text(_from)),
            ),
            GuardRow(
              title: 'Bitiş',
              subtitle: _from == _to ? 'Bütün gün' : (_from.compareTo(_to) > 0 ? 'Ertesi gün biter' : null),
              end: TextButton(onPressed: () => _pick(_to, (v) => _to = v), child: Text(_to)),
            ),
          ],
        ),
        Group(
          title: 'Ne olsun',
          children: [
            RadioGroup<String>(
              groupValue: _action,
              onChanged: (v) => setState(() => _action = v!),
              child: Column(
                children: [for (final a in _actions.entries) RadioListTile<String>(value: a.key, title: Text(a.value))],
              ),
            ),
            if (_action != 'closed')
              SitePicker(list: widget.list, sites: _sites, onChanged: (v) => setState(() => _sites = v)),
          ],
        ),
        if (widget.list.profiles.isNotEmpty)
          WhoGroup(list: widget.list, value: _profile, onChanged: (v) => setState(() => _profile = v)),
        EditorButtons(
          onRemove: widget.onRemove == null ? null : () => _done(widget.onRemove!),
          onSave: !ok
              ? null
              : () => _done(
                  () => widget.onSave(
                    GuardSchedule(
                      id: widget.schedule?.id ?? newGuardId(),
                      name: _name.text.trim(),
                      days: _days.toList()..sort(),
                      from: _from,
                      to: _to,
                      action: _action,
                      sites: _sites,
                      profile: _profile,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Kuralın kimin için olduğu.
class WhoGroup extends StatelessWidget {
  const WhoGroup({super.key, required this.list, required this.value, required this.onChanged});
  final GuardList list;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Group(
    title: 'Kimin için',
    children: [
      RadioGroup<String>(
        groupValue: value,
        onChanged: (v) => onChanged(v!),
        child: Column(
          children: [
            const RadioListTile<String>(value: '', title: Text('Herkes')),
            for (final p in list.profiles) RadioListTile<String>(value: p.id, title: Text(p.name)),
          ],
        ),
      ),
    ],
  );
}

class EditorButtons extends StatelessWidget {
  const EditorButtons({super.key, this.onRemove, required this.onSave});
  final VoidCallback? onRemove;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      if (onRemove != null)
        TextButton(
          onPressed: onRemove,
          style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          child: const Text('Sil'),
        ),
      FilledButton(onPressed: onSave, child: const Text('Kaydet')),
    ],
  );
}
