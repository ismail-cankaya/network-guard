import 'controller.dart';
import 'model.dart';

const modeTitles = {
  GuardMode.free: 'Serbest',
  GuardMode.list: 'Yasaklılar kapalı',
  GuardMode.allowlist: 'Yalnız izinliler',
  GuardMode.closed: 'Siteler kapalı',
};

const modeHints = {
  GuardMode.free: 'Bütün siteler açık; hiçbir kural uygulanmaz',
  GuardMode.list: 'Aşağıdaki siteler kapalı, ötekiler açık',
  GuardMode.allowlist: 'Yalnız aşağıdaki siteler açık, ötekiler kapalı',
  GuardMode.closed: 'Bütün siteler kapalı',
};

const deliveryTitles = {
  GuardDelivery.pending: 'Bekliyor',
  GuardDelivery.sent: 'Gönderildi, daha uygulanmadı',
  GuardDelivery.applied: 'Uygulandı',
};

const reasonTexts = {
  'site': 'Yasaklı site',
  'closed': 'Bütün siteler kapalı',
  'allowlist': 'İzinli değil',
  'schedule': 'Saat kuralı',
  'pass': 'Süreli yasak',
  'vpn': 'VPN ya da vekil sitesi',
};

String deliveryHint(GuardDelivery d, GuardHealth h) => switch (d) {
  GuardDelivery.pending => 'Değişiklik cihaza daha gitmedi. Cihaza ulaşılınca gönderilir.',
  GuardDelivery.sent => problemText(h.problem),
  GuardDelivery.applied => h.problem == null ? 'Cihaz kuralları uyguluyor.' : problemText(h.problem),
};

String problemText(String? problem) => switch (problem) {
  null => 'Cihaz kuralları birkaç saniye içinde uygulamaya başlar.',
  'port' => 'Kurallar uygulanamıyor: başka bir program bu cihazın DNS kapısını kullanıyor. İnternet açık.',
  'redirect' => 'Kurallar uygulanamıyor: sistem site sorgularını Güvenlik ağına yollamıyor. İnternet açık.',
  'direct_dns' => 'Kurallar uygulanıyor, ama bazı programlar başka bir DNS sunucusuyla kuralları aşabilir.',
  'vpn' => 'Kurallar uygulanmıyor: telefonda başka bir VPN açık. O kapanınca kurallar yeniden başlar.',
  'vpn_permission' => 'Kurallar uygulanmıyor: telefonda Güvenlik ağına VPN izni verilmeli. İnternet açık.',
  'private_dns' => 'Kurallar uygulanmıyor: telefonun ayarlarında elle yazılmış bir Özel DNS var. Ayarlar → Ağ → Özel DNS’i “Otomatik” ya da “Kapalı” yapın.',
  'browsers' => 'Kurallar uygulanıyor, ama tarayıcıların kendi DNS’i kapatılamadı; tarayıcı kuralları aşabilir.',
  _ => 'Kurallar uygulanamıyor. İnternet açık.',
};

/// Denetim günlüğü satırının başlığı.
String auditText(GuardAudit e) {
  final what = switch (e.action) {
    'netguard.unlock' => 'Kilit açma',
    'netguard.password' => 'Ebeveyn parolası',
    'netguard.rules.put' => 'Kural değişikliği',
    'netguard.log.clear' => 'Kaydı silme',
    'netguard.managers.set' => 'Yönetici seçme',
    'netguard.managers.remove' => 'Yöneticiyi çıkarma',
    _ => e.action,
  };
  return switch (e.result) {
    'denied' => '$what: reddedildi',
    'failed' => '$what: yapılamadı',
    _ => what,
  };
}

String agoText(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'az önce';
  if (d.inHours < 1) return '${d.inMinutes} dakika önce';
  return '${d.inHours} saat önce';
}

const _dayNames = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
String dayName(int d) => _dayNames[d - 1];

String daysText(List<int> days) {
  final d = [...days]..sort();
  return switch (d.join()) {
    '1234567' => 'Her gün',
    '12345' => 'Hafta içi',
    '67' => 'Hafta sonu',
    _ => d.map(dayName).join(', '),
  };
}

String hoursText(String from, String to) =>
    from == to ? 'bütün gün' : '$from–$to${from.compareTo(to) > 0 ? ' (ertesi gün)' : ''}';

String two(int n) => '$n'.padLeft(2, '0');
String clockText(int hour, int minute) => '${two(hour)}:${two(minute)}';

String minutesText(int m) =>
    m < 60 ? '$m dakika' : (m % 60 == 0 ? '${m ~/ 60} saat' : '${m ~/ 60} saat ${m % 60} dakika');
