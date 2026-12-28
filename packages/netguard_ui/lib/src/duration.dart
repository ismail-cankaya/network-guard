import 'package:material_ui/material_ui.dart';

import 'language.dart';
import 'texts.dart';
import 'widgets.dart';

/// Hazır süreler ve gün, saat, dakika ayrı ayrı seçilen özel süre. Motor en çok bir gün kabul eder.
class DurationChoice extends StatefulWidget {
  const DurationChoice({super.key, required this.onPicked, required this.give});

  /// null: şu an seçilemez.
  final ValueChanged<int>? onPicked;

  /// Özel sürenin düğmesi: "2 saat 30 dakika aç".
  final String Function(String time) give;

  @override
  State<DurationChoice> createState() => _DurationChoiceState();
}

class _DurationChoiceState extends State<DurationChoice> {
  static const _day = 24 * 60;
  bool _custom = false;
  int _days = 0, _hours = 1, _minutes = 0;

  int get _total => _days * _day + _hours * 60 + _minutes;

  void _set({int? days, int? hours, int? minutes}) => setState(() {
    final d = (days ?? _days).clamp(0, 1);
    final h = (hours ?? _hours).clamp(0, 23);
    final m = (minutes ?? _minutes).clamp(0, 55);
    // Bir gün seçiliyken saat ve dakika eklenemez.
    if (d == 1 && days == null) return;
    _days = d;
    _hours = d == 1 ? 0 : h;
    _minutes = d == 1 ? 0 : m;
  });

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pick = widget.onPicked;
    Widget preset(int m) => Expanded(
      child: FilledButton.tonal(onPressed: pick == null ? null : () => pick(m), child: Text(minutesText(m))),
    );
    Widget part(String label, int value, int step, void Function(int v) set) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(color: c.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Text(label, style: text.bodySmall),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: tx('$label: artır', '$label: more'),
              onPressed: () => set(value + step),
            ),
            Text('$value', style: text.headlineSmall),
            IconButton(
              icon: const Icon(Icons.remove),
              tooltip: tx('$label: azalt', '$label: less'),
              onPressed: value == 0 ? null : () => set(value - step),
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [preset(15), const SizedBox(width: 10), preset(30)]),
        const SizedBox(height: 10),
        Row(children: [preset(60), const SizedBox(width: 10), preset(120)]),
        const SizedBox(height: 12),
        Semantics(
          button: true,
          expanded: _custom,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _custom = !_custom),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.schedule),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tx('Özel süre', 'Custom time'), style: text.titleSmall),
                        Text(
                          tx(
                            'Gün, saat ve dakikayı kendin seç; en çok 1 gün',
                            'Choose days, hours and minutes; 1 day at most',
                          ),
                          style: text.bodySmall?.copyWith(color: muted(context)),
                        ),
                      ],
                    ),
                  ),
                  Icon(_custom ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
        ),
        if (_custom) ...[
          Row(
            children: [
              part(tx('Gün', 'Days'), _days, 1, (v) => _set(days: v)),
              const SizedBox(width: 10),
              part(tx('Saat', 'Hours'), _hours, 1, (v) => _set(hours: v)),
              const SizedBox(width: 10),
              part(tx('Dakika', 'Minutes'), _minutes, 5, (v) => _set(minutes: v)),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _total == 0 || pick == null ? null : () => pick(_total),
            child: Text(_total == 0 ? tx('Önce süre seçin', 'Choose a time first') : widget.give(minutesText(_total))),
          ),
        ],
      ],
    );
  }
}
