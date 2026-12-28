import 'controller.dart';
import 'model.dart';
import 'profiles.dart' show profileName;
import 'sites.dart' show siteTitle, sitesText;
import 'language.dart';

Map<GuardMode, String> get modeTitles => {
  GuardMode.free: tx('Serbest', 'Free'),
  GuardMode.list: tx('Yasaklılar kapalı', 'Blocked list'),
  GuardMode.allowlist: tx('Yalnız izinliler', 'Allowed only'),
  GuardMode.closed: tx('Bütün siteler kapalı', 'All sites blocked'),
};

Map<GuardMode, String> get modeHints => {
  GuardMode.free: tx('Bütün siteler açık; hiçbir kural uygulanmaz', 'All sites are open; no rule is applied'),
  GuardMode.list: tx('Yasaklı siteler açılmaz, ötekiler açık', 'Blocked sites don\'t open, the others do'),
  GuardMode.allowlist: tx('İzinli siteler açık, ötekiler kapalı', 'Allowed sites open, the others are blocked'),
  GuardMode.closed: tx('İnternet sitelerine girilemez', 'No website can be opened'),
};

Map<GuardDelivery, String> get deliveryTitles => {
  GuardDelivery.pending: tx('Bekliyor', 'Waiting'),
  GuardDelivery.sent: tx('Gönderildi, daha uygulanmadı', 'Sent, not applied yet'),
  GuardDelivery.applied: tx('Uygulandı', 'Applied'),
};

Map<String, String> get reasonTexts => {
  'site': tx('Yasaklı site', 'Blocked site'),
  'closed': tx('Bütün siteler kapalı', 'All sites blocked'),
  'allowlist': tx('İzinli değil', 'Not allowed'),
  'schedule': tx('Saat kuralı', 'Hours rule'),
  'pass': tx('Süreli yasak', 'Timed block'),
  'vpn': tx('VPN ya da vekil sitesi', 'VPN or proxy site'),
};

String deliveryHint(GuardDelivery d, GuardHealth h) => switch (d) {
  GuardDelivery.pending => tx(
    'Değişiklik cihaza daha gitmedi. Cihaza ulaşılınca gönderilir.',
    'The change hasn\'t reached the device yet. It is sent when the device can be reached.',
  ),
  GuardDelivery.sent => problemText(h.problem),
  GuardDelivery.applied =>
    h.problem == null ? tx('Cihaz kuralları uyguluyor.', 'The device is applying the rules.') : problemText(h.problem),
};

String problemText(String? problem) => switch (problem) {
  null => tx(
    'Cihaz kuralları birkaç saniye içinde uygulamaya başlar.',
    'The device starts applying the rules within a few seconds.',
  ),
  'port' => tx(
    'Kurallar uygulanamıyor: başka bir program bu cihazın DNS kapısını kullanıyor. İnternet açık.',
    'The rules can\'t be applied: another program is using this device\'s DNS port. The internet is open.',
  ),
  'redirect' => tx(
    'Kurallar uygulanamıyor: sistem site sorgularını Güvenlik ağına yollamıyor. İnternet açık.',
    'The rules can\'t be applied: the system isn\'t sending site lookups to Network Guard. The internet is open.',
  ),
  'direct_dns' => tx(
    'Kurallar uygulanıyor, ama bazı programlar başka bir DNS sunucusuyla kuralları aşabilir.',
    'The rules are applied, but some programs may get around them with another DNS server.',
  ),
  'vpn' => tx(
    'Kurallar uygulanmıyor: telefonda başka bir VPN açık. O kapanınca kurallar yeniden başlar.',
    'The rules aren\'t applied: another VPN is on on the phone. The rules resume when it is turned off.',
  ),
  'vpn_permission' => tx(
    'Kurallar uygulanmıyor: telefonda Güvenlik ağına VPN izni verilmeli. İnternet açık.',
    'The rules aren\'t applied: Network Guard needs VPN permission on the phone. The internet is open.',
  ),
  'private_dns' => tx(
    'Kurallar uygulanmıyor: telefonun ayarlarında elle yazılmış bir Özel DNS var. Ayarlar → Ağ → Özel DNS’i “Otomatik” ya da “Kapalı” yapın.',
    'The rules aren\'t applied: a Private DNS was entered by hand in the phone\'s settings. Set Settings → Network → Private DNS to “Automatic” or “Off”.',
  ),
  'browsers' => tx(
    'Kurallar uygulanıyor, ama tarayıcıların kendi DNS’i kapatılamadı; tarayıcı kuralları aşabilir.',
    'The rules are applied, but the browsers\' own DNS couldn\'t be turned off; a browser may get around the rules.',
  ),
  _ => tx('Kurallar uygulanamıyor. İnternet açık.', 'The rules can\'t be applied. The internet is open.'),
};

/// Denetim günlüğü satırının başlığı.
String auditText(GuardAudit e) {
  final what = switch (e.action) {
    'netguard.unlock' => tx('Kilit açma', 'Unlock'),
    'netguard.password' => tx('Ebeveyn parolası', 'Parent password'),
    'netguard.rules.put' => tx('Kural değişikliği', 'Rule change'),
    'netguard.log.clear' => tx('Kaydı silme', 'Log deletion'),
    'netguard.managers.set' => tx('Yönetici seçme', 'Choosing a manager'),
    'netguard.managers.remove' => tx('Yöneticiyi çıkarma', 'Removing a manager'),
    _ => e.action,
  };
  return switch (e.result) {
    'denied' => tx('$what: reddedildi', '$what: denied'),
    'failed' => tx('$what: yapılamadı', '$what: failed'),
    _ => what,
  };
}

/// Süreli izin ya da yasağın satırı: "YouTube açık".
String passText(GuardList? l, GuardPass p) {
  final what = p.sites.isEmpty || l == null ? tx('Bütün siteler', 'All sites') : sitesText(l, p.sites);
  return '$what ${p.allow ? tx('açık', 'open') : tx('kapalı', 'blocked')}';
}

/// Değişikliğin kısa anlatımı. [l], değişiklikten önceki liste; cihaza ulaşılamıyorsa null.
String editText(GuardList? l, GuardEdit e) {
  final v = e.value is Map ? (e.value! as Map).cast<String, Object?>() : null;
  switch (e.field) {
    case 'mode':
      return modeTitles[GuardMode.of(e.value)]!;
    case 'sites':
      final old = l?.sites.where((s) => s.site == e.key).firstOrNull;
      final name = siteTitle(v == null ? old ?? GuardSite(e.key!) : GuardSite.of(v));
      if (v == null) return tx('$name listeden çıkarıldı', '$name removed from the list');
      return v['action'] == 'allow' ? tx('$name izinli', '$name allowed') : tx('$name yasaklandı', '$name blocked');
    case 'schedules':
      final s = v == null ? l?.schedules.where((s) => s.id == e.key).firstOrNull : GuardSchedule.of(v);
      final name = s == null || s.name.isEmpty ? tx('Saat kuralı', 'Hours rule') : s.name;
      return v == null ? tx('$name silindi', '$name deleted') : tx('$name kaydedildi', '$name saved');
    case 'passes':
      if (v == null) return tx('Süreli kural bitirildi', 'Timed rule ended');
      final p = GuardPass.of(v);
      return '${passText(l, p)}, ${minutesText(p.minutes)}';
    case 'profiles':
      final name = v == null ? (l == null ? tx('Profil', 'Profile') : profileName(l, e.key!)) : '${v['name']}';
      return v == null
          ? tx('$name: ayrı kurallar silindi', '$name: separate rules deleted')
          : tx('$name: kurallar kaydedildi', '$name: rules saved');
    case 'protect':
      return tx('Aşma önlemleri değişti', 'Bypass protection changed');
  }
  return tx('Değişiklik', 'Change');
}

/// Birlikte yapılan değişikliklerin anlatımı.
String editsText(GuardList? l, List<GuardEdit> edits) {
  // Profille birlikte silinen saatler ayrıca yazılmaz.
  final main = edits.where((e) => e.field == 'profiles').firstOrNull;
  if (main != null) return editText(l, main);
  final first = editText(l, edits.first), more = edits.length - 1;
  return more == 0 ? first : tx('$first ve $more değişiklik daha', '$first and $more more changes');
}

String agoText(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return tx('az önce', 'just now');
  if (d.inHours < 1) return tx('${d.inMinutes} dakika önce', '${d.inMinutes} min ago');
  if (d.inDays < 2) return tx('${d.inHours} saat önce', '${d.inHours} h ago');
  return tx('${d.inDays} gün önce', '${d.inDays} days ago');
}

List<String> get _dayNames => [
  tx('Pzt', 'Mon'),
  tx('Sal', 'Tue'),
  tx('Çar', 'Wed'),
  tx('Per', 'Thu'),
  tx('Cum', 'Fri'),
  tx('Cmt', 'Sat'),
  tx('Paz', 'Sun'),
];
String dayName(int d) => _dayNames[d - 1];

String daysText(List<int> days) {
  final d = [...days]..sort();
  return switch (d.join()) {
    '1234567' => tx('Her gün', 'Every day'),
    '12345' => tx('Hafta içi', 'Weekdays'),
    '67' => tx('Hafta sonu', 'Weekend'),
    _ => d.map(dayName).join(', '),
  };
}

String hoursText(String from, String to) => from == to
    ? tx('bütün gün', 'all day')
    : '$from–$to${from.compareTo(to) > 0 ? tx(' (ertesi gün)', ' (next day)') : ''}';

String two(int n) => '$n'.padLeft(2, '0');
String clockText(int hour, int minute) => '${two(hour)}:${two(minute)}';

String minutesText(int m) => m == 24 * 60
    ? tx('1 gün', '1 day')
    : m < 60
    ? tx('$m dakika', '$m min')
    : (m % 60 == 0
          ? tx('${m ~/ 60} saat', '${m ~/ 60} h')
          : tx('${m ~/ 60} saat ${m % 60} dakika', '${m ~/ 60} h ${m % 60} min'));
