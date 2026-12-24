import 'controller.dart';
import 'model.dart';
import 'language.dart';

Map<GuardMode, String> get modeTitles => {
  GuardMode.free: tx('Serbest', 'Free'),
  GuardMode.list: tx('Yasaklılar kapalı', 'Blocked list'),
  GuardMode.allowlist: tx('Yalnız izinliler', 'Allowed only'),
  GuardMode.closed: tx('Siteler kapalı', 'Sites off'),
};

Map<GuardMode, String> get modeHints => {
  GuardMode.free: tx('Bütün siteler açık; hiçbir kural uygulanmaz', 'All sites are open; no rule is applied'),
  GuardMode.list: tx('Aşağıdaki siteler kapalı, ötekiler açık', 'The sites below are blocked, the others are open'),
  GuardMode.allowlist: tx(
    'Yalnız aşağıdaki siteler açık, ötekiler kapalı',
    'Only the sites below are open, the others are blocked',
  ),
  GuardMode.closed: tx('Bütün siteler kapalı', 'All sites blocked'),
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

String agoText(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return tx('az önce', 'just now');
  if (d.inHours < 1) return tx('${d.inMinutes} dakika önce', '${d.inMinutes} min ago');
  return tx('${d.inHours} saat önce', '${d.inHours} h ago');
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

String minutesText(int m) => m < 60
    ? tx('$m dakika', '$m min')
    : (m % 60 == 0
          ? tx('${m ~/ 60} saat', '${m ~/ 60} h')
          : tx('${m ~/ 60} saat ${m % 60} dakika', '${m ~/ 60} h ${m % 60} min'));
