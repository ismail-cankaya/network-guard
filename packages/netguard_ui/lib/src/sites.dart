import 'package:material_ui/material_ui.dart';

import 'frame.dart';
import 'domain.dart';
import 'model.dart';
import 'presets.dart';
import 'widgets.dart';
import 'language.dart';

String siteTitle(GuardSite s) => s.name.isEmpty ? displaySite(s.site) : s.name;

/// Sitelerin okunur adları; listedeki adı varsa o.
String sitesText(GuardList list, List<String> sites) {
  final names = {
    for (final s in guardPresets) s.site: s.name,
    for (final p in list.profiles)
      for (final s in p.sites) s.site: siteTitle(s),
    for (final s in list.sites) s.site: siteTitle(s),
  };
  final shown = {for (final s in sites) names[s] ?? displaySite(s)}.toList();
  // Hazır sitenin yan adresleri tek tek yazılmaz.
  final extra = {
    for (final p in guardPresets)
      if (sites.contains(p.site)) ...p.withSites.map(displaySite),
  };
  final short = shown.where((n) => !extra.contains(n)).toList();
  return short.length <= 3
      ? short.join(', ')
      : tx(
          '${short.take(2).join(', ')} ve ${short.length - 2} site daha',
          '${short.take(2).join(', ')} and ${short.length - 2} more sites',
        );
}

/// Tek türden siteler: ekleme ve çıkarma. [save] bütün listenin yeni hâlini değil, değişeni alır.
class SitesGroup extends StatelessWidget {
  const SitesGroup({super.key, required this.block, required this.sites, required this.onAdd, required this.onRemove});
  final bool block;

  /// İki türden de siteler.
  final List<GuardSite> sites;
  final Future<void> Function(List<GuardSite> added) onAdd;
  final Future<void> Function(GuardSite site) onRemove;

  @override
  Widget build(BuildContext context) {
    final mine = sites.where((s) => s.block == block).toList();
    return Group(
      title: block ? tx('Yasaklı siteler', 'Blocked sites') : tx('İzinli siteler', 'Allowed sites'),
      children: [
        for (final s in mine)
          GuardRow(
            title: siteTitle(s),
            subtitle: s.name.isEmpty ? null : displaySite(s.site),
            end: IconButton(
              icon: const Icon(Icons.close),
              tooltip: tx('${siteTitle(s)}: çıkar', '${siteTitle(s)}: remove'),
              onPressed: () => _remove(context, s),
            ),
          ),
        if (mine.isEmpty)
          GuardRow(
            title: block ? tx('Yasaklı site yok', 'No blocked sites') : tx('İzinli site yok', 'No allowed sites'),
          ),
        GuardRow(
          icon: Icons.add,
          title: block ? tx('Site yasakla', 'Block a site') : tx('İzinli site ekle', 'Add allowed site'),
          onTap: () => _add(context),
        ),
      ],
    );
  }

  Future<void> _remove(BuildContext context, GuardSite s) async {
    if (await guardConfirm(
      context,
      title: block
          ? tx('${siteTitle(s)} yeniden açılsın mı?', 'Unblock ${siteTitle(s)}?')
          : tx('${siteTitle(s)} artık izinli olmasın mı?', 'Stop allowing ${siteTitle(s)}?'),
      yes: tx('Listeden çıkar', 'Remove from list'),
    )) {
      await onRemove(s);
    }
  }

  Future<void> _add(BuildContext context) async {
    final added = await pickSites(context, block: block, taken: sites);
    if (added.isNotEmpty) await onAdd(added);
  }
}

/// Yasaklanacak ya da izin verilecek siteleri seçtirir; vazgeçilirse boş.
Future<List<GuardSite>> pickSites(BuildContext context, {required bool block, required List<GuardSite> taken}) async {
  final picked = await showDialog<List<GuardSite>>(
    context: context,
    builder: (_) => AddSiteDialog(
      title: block ? tx('Site yasakla', 'Block a site') : tx('İzinli site ekle', 'Add allowed site'),
      taken: {for (final s in taken) s.site},
    ),
  );
  return [
    for (final s in picked ?? const <GuardSite>[])
      GuardSite(s.site, block: block, name: s.name, withSites: s.withSites),
  ];
}

/// Herkes için geçerli siteler.
class SitesView extends StatelessWidget {
  const SitesView({super.key, required this.ui});
  final GuardUi ui;

  @override
  Widget build(BuildContext context) {
    final list = ui.c.list!;
    Widget group(bool block) => SitesGroup(
      block: block,
      sites: list.sites,
      onAdd: (added) => ui.edit([for (final s in added) GuardEdit.site(s)]),
      onRemove: (s) => ui.edit([GuardEdit.removeSite(s.site)]),
    );
    final only = list.mode == GuardMode.allowlist;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Seçili kipin kullandığı liste üstte durur; öteki yalnız doluysa.
        if (only) group(false),
        if (!only || list.sites.any((s) => s.block)) group(true),
        if (!only && list.sites.any((s) => !s.block)) group(false),
      ],
    );
  }
}

/// Bir kuralın sitelerini seçme; hazır sitelerin bütün adresleri birlikte girer.
class SitePicker extends StatelessWidget {
  const SitePicker({super.key, required this.list, required this.sites, required this.onChanged});
  final GuardList list;
  final List<String> sites;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) => GuardRow(
    icon: Icons.public,
    title: sites.isEmpty ? tx('Site seçin', 'Choose sites') : sitesText(list, sites),
    subtitle: tx('Siteler', 'Sites'),
    end: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sites.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: tx('Siteleri temizle', 'Clear sites'),
            onPressed: () => onChanged(const []),
          ),
        TextButton(onPressed: () => _add(context), child: Text(tx('Ekle', 'Add'))),
      ],
    ),
  );

  Future<void> _add(BuildContext context) async {
    final picked = await showDialog<List<GuardSite>>(
      context: context,
      builder: (_) => AddSiteDialog(title: tx('Site seç', 'Choose a site'), taken: sites.toSet(), known: list.sites),
    );
    if (picked != null) {
      onChanged(
        {
          ...sites,
          for (final s in picked) ...[s.site, ...s.withSites],
        }.toList(),
      );
    }
  }
}

/// Adres yazarak ya da hazır siteleri seçerek ekleme. [taken]: listede zaten olanlar.
class AddSiteDialog extends StatefulWidget {
  const AddSiteDialog({super.key, required this.title, required this.taken, this.known = const []});
  final String title;
  final Set<String> taken;

  /// Hazır sitelerden önce gösterilecek, zaten listede olan siteler.
  final List<GuardSite> known;

  @override
  State<AddSiteDialog> createState() => _AddSiteDialogState();
}

class _AddSiteDialogState extends State<AddSiteDialog> {
  final _text = TextEditingController();
  final _picked = <GuardSite>{};
  late final _choices = [
    ...widget.known,
    for (final p in guardPresets)
      if (!widget.known.any((k) => k.site == p.site)) p,
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _text.text.trim();
    final site = typed.isEmpty ? null : normalizeSite(typed);
    final taken = site != null && widget.taken.contains(site);
    final error = typed.isEmpty
        ? null
        : site == null
        ? tx('Site adresi yazın; örneğin ornek.com', 'Enter a site address, for example example.com')
        : taken
        ? tx('Bu site zaten listede', 'This site is already in the list')
        : null;
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _text,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tx('Site adresi', 'Site address'),
              hintText: 'ornek.com',
              errorText: error,
              errorMaxLines: 3,
              helperText: site == null || error != null
                  ? null
                  : tx('${displaySite(site)} ve alt adresleri', '${displaySite(site)} and its subaddresses'),
              helperMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (site != null && isWideSuffix(site))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tx(
                  'Dikkat: ${displaySite(site)} ile biten bütün siteleri kapsar.',
                  'Careful: this covers every site ending in ${displaySite(site)}.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final p in _choices)
                if (!widget.taken.contains(p.site))
                  FilterChip(
                    label: Text(siteTitle(p)),
                    selected: _picked.contains(p),
                    onSelected: (on) => setState(() => on ? _picked.add(p) : _picked.remove(p)),
                  ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Vazgeç', 'Cancel'))),
        FilledButton(
          onPressed: error != null || (site == null && _picked.isEmpty)
              ? null
              : () => Navigator.of(context).pop([
                  ..._picked,
                  if (site != null && !_picked.any((p) => p.site == site))
                    _choices.where((p) => p.site == site).firstOrNull ?? GuardSite(site),
                ]),
          child: Text(tx('Ekle', 'Add')),
        ),
      ],
    );
  }
}
