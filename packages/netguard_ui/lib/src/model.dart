import 'dart:convert';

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

  /// Cihaz bu telefonun onay anahtarını biliyor.
  bool get hasKey => _auth['key'] == true;

  /// Bu cihaz yönetici.
  bool get manager => ready ? _engine!['role'] != null : json['manager'] == true;
  bool get hasManager => manager || _engine?['hasManager'] == true;

  /// Motorun bildiği bölümler; bilmediği ekranda görünmez.
  Set<String> get features => {for (final f in _engine?['features'] as List? ?? const []) '$f'};
  bool get rulesLost => _engine?['rulesLost'] == true;
  String get version => _engine?['engine'] as String? ?? '';
  GuardHealth get health => GuardHealth.of(_engine?['health']);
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

  /// [edits] uygulanmış ve sırası [seq] olan yeni liste.
  GuardList next(Iterable<GuardEdit> edits, int seq) {
    final copy = (jsonDecode(jsonEncode(json)) as Map).cast<String, Object?>()..['seq'] = seq;
    for (final e in edits) {
      e.apply(copy);
    }
    return GuardList(copy);
  }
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

  final String field;
  final String? key;
  final Object? value;

  Json toJson() => {'field': field, 'key': ?key, 'value': value};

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
