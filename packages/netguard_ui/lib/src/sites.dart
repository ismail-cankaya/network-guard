import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'domain.dart';
import 'model.dart';
import 'presets.dart';
import 'widgets.dart';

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
  return short.length <= 3 ? short.join(', ') : '${short.take(2).join(', ')} ve ${short.length - 2} site daha';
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
      title: block ? 'Yasaklı siteler' : 'İzinli siteler',
      children: [
        for (final s in mine)
          GuardRow(
            title: siteTitle(s),
            subtitle: s.name.isEmpty ? null : displaySite(s.site),
            end: IconButton(
              icon: const Icon(Icons.close),
              tooltip: '${siteTitle(s)}: çıkar',
              onPressed: () => _remove(context, s),
            ),
          ),
        if (mine.isEmpty) GuardRow(title: block ? 'Yasaklı site yok' : 'İzinli site yok'),
        GuardRow(icon: Icons.add, title: block ? 'Site ekle' : 'İzinli site ekle', onTap: () => _add(context)),
      ],
    );
  }

  Future<void> _remove(BuildContext context, GuardSite s) async {
    if (await guardConfirm(
      context,
      title: block ? '${siteTitle(s)} yeniden açılsın mı?' : '${siteTitle(s)} artık izinli olmasın mı?',
      yes: 'Listeden çıkar',
    )) {
      await onRemove(s);
    }
  }

  Future<void> _add(BuildContext context) async {
    final picked = await showDialog<List<GuardSite>>(
      context: context,
      builder: (_) =>
          AddSiteDialog(title: block ? 'Site ekle' : 'İzinli site ekle', taken: {for (final s in sites) s.site}),
    );
    if (picked != null && picked.isNotEmpty) {
      await onAdd([for (final s in picked) GuardSite(s.site, block: block, name: s.name, withSites: s.withSites)]);
    }
  }
}

/// Herkes için geçerli siteler.
class SitesView extends StatelessWidget {
  const SitesView({super.key, required this.controller, required this.onRun});
  final GuardController controller;
  final Future<void> Function(Future<void> Function()) onRun;

  @override
  Widget build(BuildContext context) {
    final list = controller.list!;
    Widget group(bool block) => SitesGroup(
      block: block,
      sites: list.sites,
      onAdd: (added) => onRun(() => controller.editAll([for (final s in added) GuardEdit.site(s)])),
      onRemove: (s) => onRun(() => controller.edit(GuardEdit.removeSite(s.site))),
    );
    final only = list.mode == GuardMode.allowlist;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (only || list.sites.any((s) => !s.block)) group(false),
        if (!only || list.sites.any((s) => s.block)) group(true),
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
    title: sites.isEmpty ? 'Site seçin' : sitesText(list, sites),
    subtitle: 'Siteler',
    end: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sites.isNotEmpty)
          IconButton(icon: const Icon(Icons.close), tooltip: 'Siteleri temizle', onPressed: () => onChanged(const [])),
        TextButton(onPressed: () => _add(context), child: const Text('Ekle')),
      ],
    ),
  );

  Future<void> _add(BuildContext context) async {
    final picked = await showDialog<List<GuardSite>>(
      context: context,
      builder: (_) => AddSiteDialog(title: 'Site seç', taken: sites.toSet(), known: list.sites),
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
        ? 'Site adresi yazın; örneğin ornek.com'
        : taken
        ? 'Bu site zaten listede'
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
              labelText: 'Site adresi',
              hintText: 'ornek.com',
              errorText: error,
              errorMaxLines: 3,
              helperText: site == null || error != null ? null : '${displaySite(site)} ve alt adresleri',
              helperMaxLines: 3,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (site != null && isWideSuffix(site))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Dikkat: ${displaySite(site)} ile biten bütün siteleri kapsar.',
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
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: error != null || (site == null && _picked.isEmpty)
              ? null
              : () => Navigator.of(context).pop([
                  ..._picked,
                  if (site != null && !_picked.any((p) => p.site == site))
                    _choices.where((p) => p.site == site).firstOrNull ?? GuardSite(site),
                ]),
          child: const Text('Ekle'),
        ),
      ],
    );
  }
}
