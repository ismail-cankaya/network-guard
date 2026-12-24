import 'dart:convert';
import 'dart:math';

typedef Json = Map<String, Object?>;

List<Json> _list(Object? v) => [
  for (final x in v is List ? v : const <Object?>[])
    if (x is Map) x.cast<String, Object?>(),
];

/// Köprünün gördüğü durum (`netguard.status`).
class GuardStatus {
  GuardStatus(this.json);
  final Json json;

  Json get _auth => (json['auth'] as Map?)?.cast<String, Object?>() ?? const {};
  Json? get _engine => (json['status'] as Map?)?.cast<String, Object?>();

  /// `absent`, `stopped`, `update` ya da `ready`.
  String get state => json['state'] as String? ?? 'absent';
  bool get ready => state == 'ready' && _engine != null;

  /// `update` durumunda güncellenecek olan uygulama mı, motor mu.
  bool get updateApp => json['update'] == 'app';
  bool get unlocked => json['unlocked'] == true;

  /// Cihazda ebeveyn parolası var; yoksa Windows yöneticisi sorulur.
  bool get parentPassword => _auth['parentPassword'] == true;

  /// Cihazda Windows yöneticisi yok (telefon): ebeveyn parolası bu sayfada, cihazın başında konur.
  bool get ownPassword => _auth['setPassword'] == true;

  /// Köprünün denetim günlüğü bu sayfadan okunur.
  bool get audit => _auth['audit'] == true;

  /// Cihaz bu telefonun onay anahtarını biliyor.
  bool get hasKey => _auth['key'] == true;

  /// Bu cihaz yönetici ya da yedeği.
  bool get manager => ready ? _engine!['role'] != null : json['manager'] == true;
  bool get backup => _engine?['role'] == 'backup';
  bool get hasManager => manager || _engine?['hasManager'] == true;

  /// Motorun bildiği bölümler; bilmediği ekranda görünmez.
  Set<String> get features => {for (final f in _engine?['features'] as List? ?? const []) '$f'};
  bool get rulesLost => _engine?['rulesLost'] == true;

  /// Cihazın saat dilimi değişti; saat kuralları eskisiyle sürüyor.
  bool get zoneChanged => _engine?['zoneChanged'] == true;
  String get platform => _engine?['platform'] as String? ?? '';
  String get version => _engine?['engine'] as String? ?? '';
  GuardHealth get health => GuardHealth.of(_engine?['health']);
}

/// Denetim günlüğünün bir satırı (`netguard.audit`).
class GuardAudit {
  GuardAudit(Json m)
    : at = DateTime.tryParse('${m['at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      name = '${m['name'] ?? ''}',
      action = '${m['action'] ?? ''}',
      result = '${m['result'] ?? ''}',
      detail = '${m['detail'] ?? ''}';
  final DateTime at;
  final String name, action, result, detail;

  static List<GuardAudit> list(Json m) => [for (final e in _list(m['entries'])) GuardAudit(e)];
}

/// Kuralların o an gerçekten uygulanıp uygulanmadığı.
class GuardHealth {
  const GuardHealth(this.active, this.problem);
  factory GuardHealth.of(Object? v) =>
      v is Map ? GuardHealth(v['active'] == true, v['problem'] as String?) : const GuardHealth(false, null);
  final bool active;
  final String? problem;
}

enum GuardMode {
  free,
  list,
  allowlist,
  closed;

  static GuardMode of(Object? v) => values.firstWhere((m) => m.name == v, orElse: () => list);
}

/// Bir site kuralı; alt adları da kapsar.
class GuardSite {
  const GuardSite(this.site, {this.block = true, this.name = '', this.withSites = const []});
  factory GuardSite.of(Json m) => GuardSite(
    m['site'] as String? ?? '',
    block: m['action'] != 'allow',
    name: m['name'] as String? ?? '',
    withSites: [for (final x in m['with'] as List? ?? const []) '$x'],
  );
  final String site;
  final bool block;

  /// Görünen ad ("YouTube"); boş olabilir.
  final String name;

  /// Birlikte kapanan öteki adresler.
  final List<String> withSites;

  Json toJson() => {
    'site': site,
    'action': block ? 'block' : 'allow',
    if (name.isNotEmpty) 'name': name,
    if (withSites.isNotEmpty) 'with': withSites,
  };
}

/// Cihazın kural listesi. Bu ekranın bilmediği alanlar olduğu gibi kalır.
class GuardList {
  GuardList(this.json);
  final Json json;

  int get seq => (json['seq'] as num?)?.toInt() ?? 0;
  GuardMode get mode => GuardMode.of(json['mode']);
  List<GuardSite> get sites => [for (final m in _list(json['sites'])) GuardSite.of(m)];

  List<GuardSchedule> get schedules => [for (final m in _list(json['schedules'])) GuardSchedule.of(m)];
  GuardProtect get protect => GuardProtect.of(json['protect']);
  List<GuardProfile> get profiles => [for (final m in _list(json['profiles'])) GuardProfile.of(m)];

  /// Süresi [now]'da dolmamış olanlar.
  List<GuardPass> passes(DateTime now) => [
    for (final m in _list(json['passes']))
      if (GuardPass.of(m) case final p when p.until == null || p.until!.isAfter(now)) p,
  ];

  /// Başka cihazlara da gönderilebilecek kurallar.
  List<GuardEdit> shareable() => [
    GuardEdit.mode(mode),
    for (final s in sites) GuardEdit.site(s),
    for (final s in _list(json['schedules'])) GuardEdit.item('schedules', '${s['id']}', s),
    GuardEdit.protect(protect),
  ].where((e) => e.shareable).toList();

  /// [edits] uygulanmış ve sırası [seq] olan yeni liste.
  GuardList next(Iterable<GuardEdit> edits, int seq) {
    final copy = (jsonDecode(jsonEncode(json)) as Map).cast<String, Object?>()..['seq'] = seq;
    for (final e in edits) {
      e.apply(copy);
    }
    return GuardList(copy);
  }
}

/// Yeni kural kimliği.
String newGuardId() {
  final r = Random.secure();
  return [for (var i = 0; i < 8; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

List<String> _strings(Object? v) => [for (final x in v is List ? v : const <Object?>[]) '$x'];

/// Haftanın belirli saatlerinde geçerli kural.
class GuardSchedule {
  const GuardSchedule({
    required this.id,
    this.name = '',
    required this.days,
    required this.from,
    required this.to,
    this.action = 'closed',
    this.sites = const [],
    this.profile = '',
  });
  factory GuardSchedule.of(Json m) => GuardSchedule(
    id: '${m['id']}',
    name: m['name'] as String? ?? '',
    days: [for (final d in m['days'] as List? ?? const []) (d as num).toInt()],
    from: '${m['from']}',
    to: '${m['to']}',
    action: '${m['action']}',
    sites: _strings(m['sites']),
    profile: m['profile'] as String? ?? '',
  );
  final String id;
  final String name;

  /// 1 pazartesi – 7 pazar.
  final List<int> days;

  /// "HH:MM"; [to], [from]'dan küçükse ertesi gün, eşitse tam gün.
  final String from;
  final String to;

  /// `closed`: bütün siteler kapalı; `block`/`allow`: yalnız [sites].
  final String action;
  final List<String> sites;

  /// Boşsa herkes için.
  final String profile;

  Json toJson() => {
    'id': id,
    if (name.isNotEmpty) 'name': name,
    'days': days,
    'from': from,
    'to': to,
    'action': action,
    if (action != 'closed') 'sites': sites,
    if (profile.isNotEmpty) 'profile': profile,
  };
}

/// Süreli izin ya da yasak. Başlangıcını ve bitişini cihaz yazar.
class GuardPass {
  const GuardPass({
    required this.id,
    this.allow = true,
    this.sites = const [],
    this.profile = '',
    this.minutes = 0,
    this.until,
  });
  factory GuardPass.of(Json m) => GuardPass(
    id: '${m['id']}',
    allow: m['action'] != 'block',
    sites: _strings(m['sites']),
    profile: m['profile'] as String? ?? '',
    minutes: (m['minutes'] as num?)?.toInt() ?? 0,
    until: DateTime.tryParse(m['until'] as String? ?? '')?.toLocal(),
  );
  final String id;
  final bool allow;

  /// Boşsa bütün siteler.
  final List<String> sites;
  final String profile;
  final int minutes;

  /// null: cihaza daha gitmedi.
  final DateTime? until;

  Json toJson() => {
    'id': id,
    'action': allow ? 'allow' : 'block',
    if (sites.isNotEmpty) 'sites': sites,
    if (profile.isNotEmpty) 'profile': profile,
    'minutes': minutes,
  };
}

/// Bir kişinin kuralları.
class GuardProfile {
  const GuardProfile({required this.id, required this.name, this.link = '', this.mode, this.sites = const []});
  factory GuardProfile.of(Json m) => GuardProfile(
    id: '${m['id']}',
    name: m['name'] as String? ?? '',
    link: m['link'] as String? ?? '',
    mode: (m['mode'] as String? ?? '').isEmpty ? null : GuardMode.of(m['mode']),
    sites: [for (final s in _list(m['sites'])) GuardSite.of(s)],
  );
  final String id;
  final String name;

  /// Cihazdaki kişi; boşsa profil kullanılmaz.
  final String link;

  /// null: cihazın kipi.
  final GuardMode? mode;
  final List<GuardSite> sites;

  GuardProfile withSites(List<GuardSite> s) => GuardProfile(id: id, name: name, link: link, mode: mode, sites: s);

  Json toJson() => {
    'id': id,
    'name': name,
    if (link.isNotEmpty) 'link': link,
    'mode': ?mode?.name,
    if (sites.isNotEmpty) 'sites': [for (final s in sites) s.toJson()],
  };
}

/// Kuralları aşmaya karşı seçilebilen önlemler.
class GuardProtect {
  const GuardProtect({this.browsers = true, this.vpn = false});
  factory GuardProtect.of(Object? v) =>
      v is Map ? GuardProtect(browsers: v['browsers'] == true, vpn: v['vpn'] == true) : const GuardProtect();
  final bool browsers;
  final bool vpn;

  Json toJson() => {'browsers': browsers, 'vpn': vpn};
}

/// Cihazı kullanabilen kişi: bir hesap ya da çocuk profili.
class GuardPerson {
  GuardPerson(Json m) : id = '${m['id']}', name = m['name'] as String? ?? '', kid = m['kid'] == true;
  final String id;
  final String name;
  final bool kid;
}

/// Bir sitenin o an açık ya da kapalı olmasının nedeni (`netguard.check`).
class GuardCheck {
  GuardCheck(Json m)
    : site = '${m['site']}',
      block = m['block'] == true,
      reason = m['reason'] as String? ?? '',
      rule = m['rule'] as String? ?? '';
  final String site;
  final bool block;
  final String reason;
  final String rule;
}

/// Listede tek bir değişiklik. Cihazda daha yeni bir liste varsa onun üstüne yeniden yapılabilir;
/// bu yüzden bütün liste değil, yalnız değişen saklanır.
class GuardEdit {
  /// Liste alanı ([field]: `mode`).
  const GuardEdit.set(this.field, this.value) : key = null;

  /// Bir bölümün ([field]: `sites`) [key] kimlikli kaydı; [value] null ise çıkarılır.
  const GuardEdit.item(this.field, String this.key, this.value);

  factory GuardEdit.fromJson(Json m) => m['key'] == null
      ? GuardEdit.set(m['field'] as String, m['value'])
      : GuardEdit.item(m['field'] as String, m['key'] as String, m['value']);

  GuardEdit.mode(GuardMode m) : this.set('mode', m.name);
  GuardEdit.site(GuardSite s) : this.item('sites', s.site, s.toJson());
  GuardEdit.removeSite(String site) : this.item('sites', site, null);

  GuardEdit.schedule(GuardSchedule s) : this.item('schedules', s.id, s.toJson());
  GuardEdit.protect(GuardProtect p) : this.set('protect', p.toJson());
  GuardEdit.pass(GuardPass p) : this.item('passes', p.id, p.toJson());
  GuardEdit.profile(GuardProfile p) : this.item('profiles', p.id, p.toJson());

  final String field;
  final String? key;
  final Object? value;

  Json toJson() => {'field': field, 'key': ?key, 'value': value};

  /// Kişiler her cihazda ayrıdır: profiller ve profile bağlı kurallar ortak olmaz.
  bool get shareable =>
      field != 'profiles' && ((value is Map ? (value! as Map)['profile'] : null) as String? ?? '').isEmpty;

  bool replaces(GuardEdit old) => field == old.field && key == old.key;

  void apply(Json list) {
    if (key == null) {
      list[field] = value;
      return;
    }
    final id = field == 'sites' ? 'site' : 'id';
    final items = [..._list(list[field])];
    final at = items.indexWhere((m) => m[id] == key);
    if (value == null) {
      if (at >= 0) items.removeAt(at);
    } else {
      final v = (value! as Map).cast<String, Object?>();
      at >= 0 ? items[at] = v : items.add(v);
    }
    list[field] = items;
  }
}

/// Kapatılan bir site denemesi.
class GuardLogEntry {
  GuardLogEntry(Json m)
    : site = m['site'] as String? ?? '',
      reason = m['reason'] as String? ?? '',
      count = (m['count'] as num?)?.toInt() ?? 1,
      at = DateTime.tryParse(m['at'] as String? ?? '')?.toLocal() ?? DateTime.now();
  final String site;
  final String reason;
  final int count;
  final DateTime at;
}

/// Eşli bir cihaz; [role] boşsa yönetici değil.
class GuardDevice {
  const GuardDevice(this.id, this.name, this.role);
  final String id;
  final String name;
  final String role;

  static List<GuardDevice> listOf(Json m) {
    final managers = [
      for (final x in _list(m['managers'])) GuardDevice('${x['id']}', '${x['name'] ?? ''}', '${x['role']}'),
    ];
    return [
      ...managers,
      for (final x in _list(m['paired']))
        if (!managers.any((g) => g.id == x['id'])) GuardDevice('${x['id']}', '${x['name'] ?? ''}', ''),
    ];
  }
}
