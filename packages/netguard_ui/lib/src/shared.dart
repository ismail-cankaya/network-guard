import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'link.dart';
import 'model.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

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
        title: tx('Ortak kurallar', 'Shared rules'),
        children: [
          for (final MapEntry(key: id, value: c) in share.members.entries)
            GuardRow(
              icon: Icons.devices,
              title: names[id] ?? id,
              subtitle: _state(c),
              end: Wrap(
                children: [
                  if (c.waiting && _reachable(c))
                    TextButton(onPressed: () => unlock(c), child: Text(tx('Gönder', 'Send'))),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: tx('${names[id]}: ayır', '${names[id]}: separate'),
                    onPressed: () => _remove(context, id, names[id] ?? id),
                  ),
                ],
              ),
            ),
          if (others.any((p) => !share.members.containsKey(p.id)))
            GuardRow(
              icon: Icons.add,
              title: tx('Aynı kuralları alacak cihaz ekle', 'Add a device that gets the same rules'),
              subtitle: tx(
                'Buradaki değişiklikler ona da gider; profiller her cihazda ayrıdır',
                'Changes made here also go to it; profiles are separate on each device',
              ),
              onTap: () => _add(context),
            ),
        ],
      );
    },
  );

  static bool _reachable(GuardController c) => c.error == null && (c.status?.manager ?? false);

  static String _state(GuardController c) {
    final s = c.status;
    if (s != null && s.state == 'absent') return tx('Güvenlik ağı kurulu değil', 'Network Guard isn\'t installed');
    if (s != null && s.ready && !s.manager)
      return tx('Bu telefon orada yönetici değil', 'This phone isn\'t the manager there');
    if (c.rejected case final e?)
      return tx('Son değişiklik yapılamadı: ${e.message}', 'The last change couldn\'t be made: ${e.message}');
    if (c.waiting) {
      return tx(
        '${c.waitingCount} değişiklik bekliyor${_reachable(c) ? '; göndermek için onay gerekir' : ''}',
        '${c.waitingCount} changes waiting${_reachable(c) ? '; approval is needed to send them' : ''}',
      );
    }
    if (c.error != null)
      return tx('Cihaza ulaşılamıyor; değişiklikler bekletilir', 'Can\'t reach the device; changes are kept waiting');
    if (s == null) return tx('Bağlanıyor…', 'Connecting…');
    return c.list == null ? tx('Bekleyen değişiklik yok', 'No waiting changes') : deliveryTitles[c.delivery]!;
  }

  Future<void> _add(BuildContext context) async {
    var current = true;
    final id = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: Text(tx('Hangi cihaz?', 'Which device?')),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: current,
                onChanged: (v) => set(() => current = v!),
                title: Text(tx('Bugünkü kuralları da gönder', 'Send the current rules too')),
                subtitle: Text(tx('Kip, siteler, saatler ve önlemler', 'Mode, sites, hours and protection')),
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
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tx('Vazgeç', 'Cancel')))],
        ),
      ),
    );
    if (id != null) await share.add(id, current: current);
  }

  Future<void> _remove(BuildContext context, String id, String name) async {
    if (await guardConfirm(
      context,
      title: tx('$name ayrılsın mı?', 'Separate $name?'),
      body: tx(
        'Oradaki kurallar kalır; bundan sonraki değişiklikler gitmez, bekleyenler silinir.',
        'The rules there stay; later changes aren\'t sent and waiting ones are deleted.',
      ),
      yes: tx('Ayır', 'Separate'),
    )) {
      await share.remove(id);
    }
  }
}
