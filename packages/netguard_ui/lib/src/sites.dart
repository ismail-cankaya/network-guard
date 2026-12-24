import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'domain.dart';
import 'model.dart';
import 'presets.dart';
import 'widgets.dart';

String siteTitle(GuardSite s) => s.name.isEmpty ? displaySite(s.site) : s.name;

/// Yasaklı siteler: ekleme ve çıkarma.
class SitesView extends StatelessWidget {
  const SitesView({super.key, required this.controller, required this.onRun});
  final GuardController controller;
  final Future<void> Function(Future<void> Function()) onRun;

  @override
  Widget build(BuildContext context) {
    final sites = controller.list!.sites.where((s) => s.block).toList();
    return Group(
      title: 'Yasaklı siteler',
      children: [
        for (final s in sites)
          GuardRow(
            title: siteTitle(s),
            subtitle: s.name.isEmpty ? null : displaySite(s.site),
            end: IconButton(
              icon: const Icon(Icons.close),
              tooltip: '${siteTitle(s)}: çıkar',
              onPressed: () => _remove(context, s),
            ),
          ),
        if (sites.isEmpty) const GuardRow(title: 'Yasaklı site yok'),
        GuardRow(icon: Icons.add, title: 'Site ekle', onTap: () => _add(context)),
      ],
    );
  }

  Future<void> _remove(BuildContext context, GuardSite s) async {
    if (await guardConfirm(context, title: '${siteTitle(s)} yeniden açılsın mı?', yes: 'Listeden çıkar')) {
      await onRun(() => controller.edit(GuardEdit.removeSite(s.site)));
    }
  }

  Future<void> _add(BuildContext context) async {
    final picked = await showDialog<List<GuardSite>>(
      context: context,
      builder: (_) => AddSiteDialog(title: 'Site ekle', taken: {for (final s in controller.list!.sites) s.site}),
    );
    if (picked != null && picked.isNotEmpty) {
      await onRun(() => controller.editAll([for (final s in picked) GuardEdit.site(s)]));
    }
  }
}

/// Adres yazarak ya da hazır siteleri seçerek ekleme. [taken]: listede zaten olanlar.
class AddSiteDialog extends StatefulWidget {
  const AddSiteDialog({super.key, required this.title, required this.taken});
  final String title;
  final Set<String> taken;

  @override
  State<AddSiteDialog> createState() => _AddSiteDialogState();
}

class _AddSiteDialogState extends State<AddSiteDialog> {
  final _text = TextEditingController();
  final _picked = <GuardSite>{};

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
              for (final p in guardPresets)
                if (!widget.taken.contains(p.site))
                  FilterChip(
                    label: Text(p.name),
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
                    guardPresets.where((p) => p.site == site).firstOrNull ?? GuardSite(site),
                ]),
          child: const Text('Ekle'),
        ),
      ],
    );
  }
}
