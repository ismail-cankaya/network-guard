import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'language.dart';
import 'model.dart';
import 'texts.dart';
import 'widgets.dart';

/// Sayfaların ortak kullandıkları: denetleyici, değişiklik yapma ve alt sayfa açma.
abstract interface class GuardUi {
  GuardController get c;

  /// Eylemi yapar, sonucu cihazın adıyla bildirir; aynı anda bir tane.
  Future<bool> run(Future<void> Function() f, {String? done});

  /// Kural değişikliği; [run] ile.
  Future<bool> edit(List<GuardEdit> edits);

  /// Üstünde cihaz çubuğu olan alt sayfa.
  Future<void> page(BuildContext context, String title, Widget child);
}

/// Bu genişlikten sonra başlıklar sekme olur ve sayfa iki sütuna bölünür.
const guardWide = 720.0;

/// Geniş yerde iki sütun, dar yerde önce [left] sonra [right].
class GuardColumns extends StatelessWidget {
  const GuardColumns({super.key, required this.left, required this.right});
  final List<Widget> left, right;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      Widget column(List<Widget> children) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      if (box.maxWidth < 600) return column([...left, ...right]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(left)),
          const SizedBox(width: 16),
          Expanded(child: column(right)),
        ],
      );
    },
  );
}

/// Geniş yerde başlıklar.
class GuardTabs extends StatelessWidget {
  const GuardTabs({super.key, required this.titles, required this.selected, required this.onSelected});
  final List<String> titles;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, t) in titles.indexed)
              Semantics(
                button: true,
                selected: i == selected,
                child: InkWell(
                  onTap: () => onSelected(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(width: 2.5, color: i == selected ? c.primary : Colors.transparent),
                      ),
                    ),
                    child: Text(
                      t,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: i == selected ? c.onSurface : c.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Telefondaki başlık kutusu.
class GuardTile extends StatelessWidget {
  const GuardTile({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 118),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: Theme.of(context).colorScheme.onSecondaryContainer),
                    const SizedBox(height: 16),
                    Text(title, style: text.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitle, style: text.bodySmall?.copyWith(color: muted(context))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kutuları ikişer ikişer, satırdakiler eşit yükseklikte dizer.
class GuardTiles extends StatelessWidget {
  const GuardTiles(this.tiles, {super.key});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < tiles.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 12),
                Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
              ],
            ),
          ),
        ),
    ],
  );
}

/// Dar ekranda alttan açılan sayfa, geniş ekranda pencere.
Future<T?> showGuardSheet<T>(BuildContext context, {required String title, String? subtitle, required Widget child}) {
  Widget body(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(title, style: text.titleLarge)),
          if (subtitle case final s?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(s, style: text.bodyMedium?.copyWith(color: muted(context))),
            ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<T>(context: context, isScrollControlled: true, useSafeArea: true, builder: body);
  }
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: body(context)),
    ),
  );
}

/// Gönderilmeyi bekleyen değişiklikler; her birinden vazgeçilebilir. Bekleyen yoksa boş.
class GuardPending extends StatelessWidget {
  const GuardPending(this.controller, {super.key});
  final GuardController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final now = DateTime.now();
      final list = controller.pending;
      if (list.isEmpty) return const SizedBox.shrink();
      return Group(
        title: tx('Gönderilmeyi bekleyen', 'Waiting to be sent'),
        children: [
          for (final (e, at) in list)
            GuardRow(
              icon: Icons.schedule,
              title: editText(controller.list, e),
              subtitle: agoText(at, now),
              end: TextButton(
                onPressed: () => controller.drop(e),
                child: Text(tx('Vazgeç', 'Drop'), semanticsLabel: tx('Bu değişiklikten vazgeç', 'Drop this change')),
              ),
            ),
        ],
      );
    },
  );
}
