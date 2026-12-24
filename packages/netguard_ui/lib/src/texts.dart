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

const reasonTexts = {'site': 'Yasaklı site', 'closed': 'Bütün siteler kapalı'};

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
  _ => 'Kurallar uygulanamıyor. İnternet açık.',
};

String agoText(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'az önce';
  if (d.inHours < 1) return '${d.inMinutes} dakika önce';
  return '${d.inHours} saat önce';
}
