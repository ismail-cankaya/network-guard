import 'dart:async';
import 'dart:convert';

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
  GuardController(this.link, {this.id = '', this.approver, this.store, this.local = false, this.own = false}) {
    _sub = link.changes.listen((_) => unawaited(refresh()), onError: (Object _) {});
    unawaited(_loaded = _load());
    unawaited(refresh());
  }

  /// Cihazın eşleşme kimliği.
  final String id;

  /// Yoksa bekleyenler ekran kapanınca kaybolur.
  final GuardStore? store;
  late final Future<void> _loaded;

  /// Süreli izin bundan uzun beklerse gönderilmez: günler sonra başlaması beklenmez.
  static const passWait = Duration(hours: 1);

  final GuardLink link;
  final GuardApprover? approver;
  final bool local;

  /// Ekran Güvenlik ağının kendi uygulamasında: bu cihazın kurallarını başındaki kişi yönetir (ADR-0023).
  final bool own;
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
  final _since = <GuardEdit, DateTime>{};
  bool _sending = false;

  /// Cihazın kabul etmediği son değişikliğin nedeni.
  GuardException? rejected;

  /// Kullanıcının bu ekranda yaptığı değişiklikler ([queue] ile gelenler değil).
  void Function(List<GuardEdit> edits)? edited;

  /// Ekranda görünen liste: cihazdaki ile gönderilmeyi bekleyenler.
  GuardList? get list => _list?.next(_pending, _list!.seq);
  bool get waiting => _pending.isNotEmpty;
  int get waitingCount => _pending.length;

  /// Gönderilmeyi bekleyenler ve ne zaman yapıldıkları.
  List<(GuardEdit, DateTime)> get pending => [for (final e in _pending) (e, _since[e]!)];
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
      final s = status!;
      if (s.ready && s.hasManager && !s.manager) await discard(); // görev başkasına geçti
      if (unlocked && s.manager && s.ready) await _read();
    } on GuardException catch (e) {
      error = e;
      _changed();
      return;
    }
    if (waiting) await _tryFlush(); // bağlantı geri geldi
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

  /// Telefonun başında ebeveyn parolasını koyar ya da değiştirir; ilki sayfayı da açar.
  Future<void> setPassword(String password) async =>
      _take(await link.call('netguard.password', {'password': password}));

  Future<List<GuardAudit>> audit() async => GuardAudit.list(await link.call('netguard.audit'));

  Future<void> _unlock(Json proof) async {
    _take(await link.call('netguard.unlock', proof));
    if (status!.manager && status!.ready) await _read();
    await _loaded;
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
    _put(edits);
    edited?.call(edits);
    await flush();
  }

  /// Başka bir cihazın sayfasında yapılan ortak değişiklik: gidebilirse gider, gidemezse bekler.
  Future<void> queue(List<GuardEdit> edits) async {
    await _loaded;
    _put(edits);
    await _tryFlush();
  }

  /// Bekleyenleri siler.
  Future<void> discard() async {
    await _loaded;
    if (_pending.isEmpty) return;
    _pending.clear();
    await _saved();
    _changed();
  }

  /// Bekleyen tek değişiklikten vazgeçer.
  Future<void> drop(GuardEdit e) async {
    if (_sending || !_pending.remove(e)) return;
    _changed();
    await _saved();
  }

  void _put(List<GuardEdit> edits, [DateTime? since]) {
    for (final e in edits) {
      _pending
        ..removeWhere(e.replaces)
        ..add(e);
      _since[e] = since ?? DateTime.now();
    }
    rejected = null;
    unawaited(_saved());
    _changed();
  }

  Future<void> _tryFlush() async {
    try {
      await flush();
    } on GuardException catch (e) {
      if (!e.later) rejected = e;
      _changed();
    }
  }

  String get _key => 'pending.$id';

  Future<void> _load() async {
    final String? v;
    try {
      v = await store?.read(_key);
    } on Object {
      return; // okunamayan kayıt yeni değişiklikleri engellemesin
    }
    if (v == null || _disposed) return;
    final List<(GuardEdit, DateTime)> old;
    try {
      old = [
        for (final m in jsonDecode(v) as List)
          if ((m as Map).cast<String, Object?>() case final e)
            (GuardEdit.fromJson(e), DateTime.parse(e['since']! as String)),
      ];
    } on Object {
      // bozuk kayıt: silinir ya da o arada yapılanlarla değişir
      await _saved().catchError((Object _) {});
      return;
    }
    for (final (e, at) in old) {
      if (_pending.any((n) => n.replaces(e))) continue; // o arada yenisi yapıldı
      _pending.add(e);
      _since[e] = at;
    }
    _changed();
  }

  Future<void> _saves = Future.value();
  Future<void> _saved() {
    _since.removeWhere((e, _) => !_pending.contains(e));
    final s = store;
    if (s == null) return Future.value();
    final v = _pending.isEmpty
        ? null
        : jsonEncode([
            for (final e in _pending) {...e.toJson(), 'since': _since[e]!.toUtc().toIso8601String()},
          ]);
    return _saves = _saves.then((_) => s.write(_key, v), onError: (Object _) => s.write(_key, v));
  }

  void _dropOldPasses() => _pending.removeWhere(
    (e) => e.field == 'passes' && e.value != null && DateTime.now().difference(_since[e]!) > passWait,
  );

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
    await _loaded;
    if (_sending || _list == null || _pending.isEmpty) return;
    _sending = true;
    _dropOldPasses();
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
      unawaited(_saved());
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
  Future<void> setManager(String id) => _manage('netguard.managers.set', {'id': id});
  Future<void> setBackup(String id) => _manage('netguard.managers.set', {'id': id, 'role': 'backup'});
  Future<void> removeManager(String id) => _manage('netguard.managers.remove', {'id': id});

  Future<void> _manage(String method, Json params) async {
    await link.call(method, params);
    await refresh();
  }
}
