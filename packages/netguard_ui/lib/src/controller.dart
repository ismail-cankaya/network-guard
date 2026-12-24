import 'dart:async';

import 'package:flutter/foundation.dart';

import 'link.dart';
import 'model.dart';

/// Son değişikliğin nerede olduğu.
enum GuardDelivery {
  /// Cihaza daha gitmedi.
  pending,

  /// Cihaz kaydetti, ama daha uygulamıyor.
  sent,

  /// Cihaz uyguluyor.
  applied,
}

/// Tek bir cihazın Güvenlik ağı. [local]: ekran, denetlenen cihazın kendisinde açık.
class GuardController extends ChangeNotifier {
  GuardController(this.link, {this.approver, this.local = false}) {
    _sub = link.changes.listen((_) => unawaited(refresh()), onError: (Object _) {});
    unawaited(refresh());
  }

  final GuardLink link;
  final GuardApprover? approver;
  final bool local;
  late final StreamSubscription<void> _sub;
  bool _disposed = false;

  GuardStatus? status;

  /// Durum okunamadı.
  GuardException? error;

  GuardList? _list; // cihazdaki
  GuardHealth? _health;

  /// Cihazdaki kişiler ve o an geçerli profil.
  List<GuardPerson> people = const [];
  String? profile;
  final _pending = <GuardEdit>[];
  bool _sending = false;

  /// Ekranda görünen liste: cihazdaki ile gönderilmeyi bekleyenler.
  GuardList? get list => _list?.next(_pending, _list!.seq);
  bool get waiting => _pending.isNotEmpty;
  bool get unlocked => status?.unlocked ?? false;
  GuardHealth get health => _health ?? status?.health ?? const GuardHealth(false, null);
  GuardDelivery get delivery =>
      waiting ? GuardDelivery.pending : (health.active ? GuardDelivery.applied : GuardDelivery.sent);

  @override
  void dispose() {
    _disposed = true;
    _sub.cancel();
    // Sayfa kapanınca bir sonraki açılış yeniden onay ister.
    if (unlocked) link.call('netguard.lock').ignore();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    try {
      _take(await link.call('netguard.status'));
      if (unlocked && status!.manager && status!.ready) await _read();
    } on GuardException catch (e) {
      error = e;
      _changed();
    }
  }

  void _take(Json m) {
    status = GuardStatus(m);
    error = null;
    _health = null;
    if (!unlocked || !status!.manager) _list = null;
    _changed();
  }

  Future<void> _read() async {
    try {
      _rules(await link.call('netguard.rules.get'));
    } on GuardException catch (e) {
      if (e.reason != 'proof_required' && e.reason != 'not_manager') rethrow;
      _list = null;
      _changed();
    }
  }

  void _rules(Json m) {
    _list = GuardList((m['list'] as Map).cast<String, Object?>());
    _health = GuardHealth.of(m['health']);
    people = [for (final x in m['people'] as List? ?? const []) GuardPerson((x as Map).cast<String, Object?>())];
    profile = m['profile'] as String?;
    _changed();
  }

  Future<void> unlock(String password, {String? account}) => _unlock({'password': password, 'account': ?account});

  Future<void> _unlock(Json proof) async {
    _take(await link.call('netguard.unlock', proof));
    if (status!.manager && status!.ready) await _read();
    await flush();
  }

  /// Parmak iziyle açar. false: parola sorulmalı (anahtar yok, geçersiz ya da vazgeçildi).
  Future<bool> unlockWithKey({required String title, required String cancel}) async {
    final a = approver;
    if (a == null || !(status?.hasKey ?? false)) return false;
    try {
      if (!await a.has()) return false;
      final nonce = (await link.call('netguard.nonce'))['nonce']! as String;
      final signature = await a.sign(nonce, title: title, cancel: cancel);
      if (signature == null) return false;
      await _unlock({'signature': signature});
      return true;
    } on GuardException catch (e) {
      if (e.reason == 'bad_signature') return false;
      rethrow;
    }
  }

  /// Bundan sonra parola yerine parmak izi.
  Future<void> addKey() async => _take2(await link.call('netguard.key', {'key': await approver!.create()}));

  void _take2(Json m) {
    status = GuardStatus(m);
    _changed();
  }

  Future<void> edit(GuardEdit e) => editAll([e]);

  /// Değişikliği hemen gösterir ve yollar. Cihaza ulaşılamazsa bekler; reddedilirse geri alınır.
  Future<void> editAll(List<GuardEdit> edits) async {
    for (final e in edits) {
      _pending
        ..removeWhere(e.replaces)
        ..add(e);
    }
    _changed();
    await flush();
  }

  /// Kayıttaki [site]'ye izin verir: o anki kişinin kendi "Yalnız izinliler" kipi varsa onun
  /// profiline, yoksa herkesin listesine.
  Future<void> allow(String site) {
    final l = list!, allowed = GuardSite(site, block: false);
    final p = l.profiles.where((p) => p.id == profile && p.mode == GuardMode.allowlist).firstOrNull;
    if (p == null) return edit(GuardEdit.site(allowed));
    return edit(GuardEdit.profile(p.withSites([...p.sites.where((s) => s.site != site), allowed])));
  }

  /// Bekleyenleri cihazdaki listenin üstüne koyup yollar.
  Future<void> flush() async {
    if (_sending || _list == null) return;
    _sending = true;
    try {
      for (var tries = 0; _pending.isNotEmpty; tries++) {
        final batch = [..._pending];
        try {
          final m = await link.call('netguard.rules.put', {'list': _list!.next(batch, _list!.seq + 1).json});
          _pending.removeWhere(batch.contains);
          _rules(m);
          tries = 0;
        } on GuardException catch (e) {
          if (e.reason == 'stale' && tries < 5) {
            _rules(await link.call('netguard.rules.get'));
            continue;
          }
          if (!e.later) _pending.removeWhere(batch.contains);
          rethrow;
        }
      }
    } finally {
      _sending = false;
      _changed();
    }
  }

  Future<GuardCheck> check(String site) async => GuardCheck(await link.call('netguard.check', {'site': site}));

  Future<List<GuardLogEntry>> log() async => [
    for (final x in (await link.call('netguard.log.get'))['entries'] as List? ?? const [])
      GuardLogEntry((x as Map).cast<String, Object?>()),
  ];
  Future<void> clearLog() => link.call('netguard.log.clear');

  Future<List<GuardDevice>> devices() async => GuardDevice.listOf(await link.call('netguard.managers.get'));
  Future<void> setManager(String id) => _manage('netguard.managers.set', id);
  Future<void> removeManager(String id) => _manage('netguard.managers.remove', id);

  Future<void> _manage(String method, String id) async {
    await link.call(method, {'id': id});
    await refresh();
  }
}
