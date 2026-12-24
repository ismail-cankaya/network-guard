import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'link.dart';
import 'model.dart';
import 'texts.dart';
import 'widgets.dart';

/// Ortak kurallar: seçilen cihazlardan birinde yapılan değişiklik ötekilere de gider. Seçim yalnız
/// bu telefonda durur.
class GuardShare extends ChangeNotifier {
  GuardShare(this.controller, this.peers) {
    controller.edited = _edited;
    unawaited(_load());
  }

  static const _key = 'shared';
  final GuardController controller;
  final GuardPeers peers;
  Set<String> _ids = {};
  final _open = <String, GuardController>{};
  bool _disposed = false;

  Future<void> _load() async {
    final v = await controller.store?.read(_key);
    if (v == null || _disposed) return;
    _ids = {for (final x in jsonDecode(v) as List) '$x'};
    _sync();
  }

  /// Bu cihazla aynı kuralları alan, hâlâ eşli cihazlar.
  Map<String, GuardController> get members => Map.unmodifiable(_open);

  void _sync() {
    final want = _ids.contains(controller.id)
        ? {
            for (final p in peers.others)
              if (_ids.contains(p.id)) p.id,
          }
        : const <String>{};
    for (final id in _open.keys.toSet().difference(want)) {
      _open.remove(id)!.dispose();
    }
    for (final id in want.difference(_open.keys.toSet())) {
      _open[id] = peers.open(id)..addListener(notifyListeners);
    }
    notifyListeners();
  }

  /// [current]: bugünkü ortak kurallar da gitsin.
  Future<void> add(String id, {required bool current}) async {
    _ids = {..._ids, controller.id, id};
    await _save();
    _sync();
    if (current) await _open[id]?.queue(controller.list!.shareable());
  }

  Future<void> remove(String id) async {
    _ids = {..._ids}..remove(id);
    if (_ids.length < 2) _ids = {};
    await _open[id]?.discard();
    await _save();
    _sync();
  }

  Future<void> _save() async => controller.store?.write(_key, _ids.isEmpty ? null : jsonEncode([..._ids]));

  void _edited(List<GuardEdit> edits) {
    final common = edits.where((e) => e.shareable).toList();
    if (common.isEmpty) return;
    for (final c in _open.values) {
      unawaited(c.queue(common));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    controller.edited = null;
    for (final c in _open.values) {
      c.dispose();
    }
    super.dispose();
  }
}

/// Ortak kuralları alan cihazlar ve değişikliğin onlarda nerede olduğu.
class SharedGroup extends StatelessWidget {
  const SharedGroup({super.key, required this.share, required this.unlock});
  final GuardShare share;

  /// Cihazı parolayla ya da parmak iziyle açar; bekleyenler ardından gider.
  final Future<void> Function(GuardController c) unlock;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: share,
    builder: (context, _) {
      final others = share.peers.others;
      final names = {for (final p in others) p.id: p.name};
      return Group(
        title: 'Ortak kurallar',
        children: [
          for (final MapEntry(key: id, value: c) in share.members.entries)
            GuardRow(
              icon: Icons.devices,
              title: names[id] ?? id,
              subtitle: _state(c),
              end: Wrap(
                children: [
                  if (c.waiting && _reachable(c)) TextButton(onPressed: () => unlock(c), child: const Text('Gönder')),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: '${names[id]}: ayır',
                    onPressed: () => _remove(context, id, names[id] ?? id),
                  ),
                ],
              ),
            ),
          if (others.any((p) => !share.members.containsKey(p.id)))
            GuardRow(
              icon: Icons.add,
              title: 'Aynı kuralları alacak cihaz ekle',
              subtitle: 'Buradaki değişiklikler ona da gider; profiller her cihazda ayrıdır',
              onTap: () => _add(context),
            ),
        ],
      );
    },
  );

  static bool _reachable(GuardController c) => c.error == null && (c.status?.manager ?? false);

  static String _state(GuardController c) {
    final s = c.status;
    if (s != null && s.state == 'absent') return 'Güvenlik ağı kurulu değil';
    if (s != null && s.ready && !s.manager) return 'Bu telefon orada yönetici değil';
    if (c.rejected case final e?) return 'Son değişiklik yapılamadı: ${e.message}';
    if (c.waiting) {
      return '${c.waitingCount} değişiklik bekliyor${_reachable(c) ? '; göndermek için onay gerekir' : ''}';
    }
    if (c.error != null) return 'Cihaza ulaşılamıyor; değişiklikler bekletilir';
    if (s == null) return 'Bağlanıyor…';
    return c.list == null ? 'Bekleyen değişiklik yok' : deliveryTitles[c.delivery]!;
  }

  Future<void> _add(BuildContext context) async {
    var current = true;
    final id = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Hangi cihaz?'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: current,
                onChanged: (v) => set(() => current = v!),
                title: const Text('Bugünkü kuralları da gönder'),
                subtitle: const Text('Kip, siteler, saatler ve önlemler'),
              ),
              for (final p in share.peers.others)
                if (!share.members.containsKey(p.id))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.devices),
                    title: Text(p.name),
                    onTap: () => Navigator.of(context).pop(p.id),
                  ),
            ],
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Vazgeç'))],
        ),
      ),
    );
    if (id != null) await share.add(id, current: current);
  }

  Future<void> _remove(BuildContext context, String id, String name) async {
    if (await guardConfirm(
      context,
      title: '$name ayrılsın mı?',
      body: 'Oradaki kurallar kalır; bundan sonraki değişiklikler gitmez, bekleyenler silinir.',
      yes: 'Ayır',
    )) {
      await share.remove(id);
    }
  }
}
