import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'fake_link.dart';

Future<void> show(
  WidgetTester t,
  FakeLink link, {
  bool local = false,
  GuardApprover? approver,
  Future<void> Function()? onSetup,
}) async {
  final c = GuardController(link, local: local, approver: approver);
  addTearDown(c.dispose);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [GuardView(controller: c, onSetup: onSetup)],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    final v = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    v.physicalSize = const Size(420, 1800);
    v.devicePixelRatio = 1;
    addTearDown(v.reset);
  });

  testWidgets('kurulu değil, durmuş ve eski motor', (t) async {
    await show(t, FakeLink(state: 'absent', manager: false));
    expect(find.text('Güvenlik ağı bu cihazda kurulu değil'), findsOneWidget);
    expect(find.text('İnternet'), findsNothing);
    await show(t, FakeLink(state: 'stopped'));
    expect(find.textContaining('kurallar uygulanmıyor'), findsOneWidget);
    await show(t, FakeLink(state: 'update', update: 'engine'));
    expect(find.text('Güncelle'), findsOneWidget);
    expect(find.textContaining('eski kurallar çalışır'), findsOneWidget);
  });

  testWidgets('telefonun başında parola konur, izin verilir, günlük okunur', (t) async {
    var setup = 0;
    final link = FakeLink(
      manager: false,
      hasManager: false,
      unlocked: false,
      parentPassword: false,
      ownPassword: true,
      health: {'active': false, 'problem': 'vpn_permission'},
    );
    await show(t, link, local: true, onSetup: () async => setup++);
    await t.tap(find.text('İzin ver'));
    await t.pumpAndSettle();
    expect(setup, 1);
    await t.tap(find.text('Belirle'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'gizli');
    await t.enterText(find.byType(TextField).last, 'gizl');
    await t.tap(find.text('Kaydet'));
    await t.pumpAndSettle();
    expect(find.text('İki parola aynı değil'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'gizli');
    await t.tap(find.text('Kaydet'));
    await t.pumpAndSettle();
    expect(link.last('netguard.password'), {'password': 'gizli'});
    expect(find.text('Yönetici yap'), findsWidgets);
    await t.tap(find.text('Denetim günlüğü'));
    await t.pumpAndSettle();
    expect(find.text('Kilit açma: reddedildi'), findsOneWidget);
  });

  testWidgets('parolasız telefonu uzaktaki açamaz', (t) async {
    await show(t, FakeLink(unlocked: false, parentPassword: false, ownPassword: true));
    expect(find.textContaining('parolayı belirleyin'), findsOneWidget);
    expect(find.text('Aç'), findsNothing);
  });

  testWidgets('yönetici olmayan kuralları görmez', (t) async {
    final link = FakeLink(manager: false);
    await show(t, link);
    expect(find.textContaining('Kuralları başka bir cihaz yönetiyor'), findsOneWidget);
    expect(find.text('Aç'), findsNothing);
    expect(link.calls.map((c) => c.$1), everyElement('netguard.status'));
  });

  testWidgets('parola sorulur, yanlışta neden yazar', (t) async {
    await show(t, FakeLink(unlocked: false));
    expect(find.text('Site yasakla'), findsNothing);
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'yanlis');
    await t.pump();
    await t.tap(find.text('Aç').last);
    await t.pumpAndSettle();
    expect(find.text('Parola yanlış. 4 deneme kaldı'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'dogru');
    await t.pump();
    await t.tap(find.text('Aç').last);
    await t.pumpAndSettle();
    expect(find.text('Site yasakla'), findsOneWidget);
  });

  testWidgets('ebeveyn parolası yoksa Windows yöneticisi sorulur', (t) async {
    final link = FakeLink(unlocked: false, parentPassword: false);
    await show(t, link);
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'yonetici');
    await t.enterText(find.byType(TextField).last, 'dogru');
    await t.pump();
    await t.tap(find.text('Aç').last);
    await t.pumpAndSettle();
    expect(link.last('netguard.unlock'), {'password': 'dogru', 'account': 'yonetici'});
  });

  testWidgets('parmak iziyle açılır; vazgeçilince parola sorulur', (t) async {
    final link = FakeLink(unlocked: false, key: true), a = FakeApprover()..signature = null;
    await show(t, link, approver: a);
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();
    expect(find.text('Ebeveyn parolası'), findsWidgets);
    await t.tap(find.text('Vazgeç'));
    await t.pumpAndSettle();
    a.signature = 'imza';
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();
    expect(find.text('Site yasakla'), findsOneWidget);
  });

  testWidgets('hazır site ve yazılan adres eklenir', (t) async {
    final link = FakeLink();
    await show(t, link);
    await t.tap(find.text('Site yasakla'));
    await t.pumpAndSettle();
    await t.tap(find.text('YouTube'));
    await t.enterText(find.byType(TextField), 'olmaz');
    await t.pump();
    expect(find.textContaining('Site adresi yazın'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Ekle')).onPressed, isNull);
    await t.enterText(find.byType(TextField), 'https://www.Örnek.com/a');
    await t.pump();
    expect(find.text('örnek.com ve alt adresleri'), findsOneWidget);
    await t.tap(find.text('Ekle'));
    await t.pumpAndSettle();
    final sites = link.list['sites']! as List;
    expect([for (final s in sites) s['site']], ['youtube.com', 'xn--rnek-4qa.com']);
    expect(sites.first['with'], contains('youtu.be'));
    expect(find.text('Uygulandı'), findsOneWidget);
    expect(find.text('YouTube yasaklandı ve 1 değişiklik daha'), findsOneWidget);
    await openTab(t, 'Siteler');
    expect(find.text('örnek.com'), findsOneWidget);
  });

  testWidgets('bütün uzantı için uyarır', (t) async {
    await show(t, FakeLink());
    await t.tap(find.text('Site yasakla'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'com.tr');
    await t.pump();
    expect(find.textContaining('bütün siteleri kapsar'), findsOneWidget);
  });

  testWidgets('site onayla çıkar', (t) async {
    final link = FakeLink(
      list: {
        'seq': 1,
        'mode': 'list',
        'sites': [
          {'site': 'youtube.com', 'action': 'block', 'name': 'YouTube'},
        ],
      },
    );
    await show(t, link);
    await openTab(t, 'Siteler');
    await t.tap(find.byTooltip('YouTube: çıkar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Listeden çıkar'));
    await t.pumpAndSettle();
    expect(link.list['sites'], isEmpty);
    expect(link.list['seq'], 2);
  });

  testWidgets('kip değişir; siteler kapalı onay ister; bilinmeyen kip görünmez', (t) async {
    final link = FakeLink();
    await show(t, link);
    await openTab(t, 'Siteler');
    expect(find.text('Yalnız izinliler'), findsNothing);
    await t.tap(find.text('Bütün siteler kapalı'));
    await t.pumpAndSettle();
    await t.tap(find.text('Vazgeç'));
    await t.pumpAndSettle();
    expect(link.list['mode'], 'list');
    await t.tap(find.text('Bütün siteler kapalı'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kapat'));
    await t.pumpAndSettle();
    expect(link.list['mode'], 'closed');
    await t.tap(find.text('Serbest'));
    await t.pumpAndSettle();
    expect(link.list['mode'], 'free');
  });

  testWidgets('bekliyor, gönderildi ve uygulanamıyor ayrı görünür', (t) async {
    final link = FakeLink();
    await show(t, link);
    link.fail = const GuardException(GuardException.offline, 'Cihaza ulaşılamıyor');
    await openTab(t, 'Siteler');
    await t.tap(find.text('Serbest'));
    await t.pumpAndSettle();
    expect(find.text('Bekliyor'), findsOneWidget);
    expect(find.text('Serbest, bekliyor. Cihaza ulaşılamıyor'), findsOneWidget);
    await backHome(t);
    link
      ..fail = null
      ..health = {'active': false, 'problem': 'redirect'};
    await t.tap(find.text('Gönder'));
    await t.pumpAndSettle();
    expect(find.text('Gönderildi, daha uygulanmadı'), findsOneWidget);
    expect(find.textContaining('İnternet açık'), findsOneWidget);
    link.health = {'active': true};
    link.events.add(null);
    await t.pumpAndSettle();
    expect(find.text('Uygulandı'), findsOneWidget);
  });

  testWidgets('kayıt nedeniyle görünür', (t) async {
    final link = FakeLink(
      log: [
        {'site': 'm.youtube.com', 'reason': 'site', 'count': 3, 'at': DateTime.now().toUtc().toIso8601String()},
      ],
    );
    await show(t, link);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await t.tap(find.text('Listeyi aç'));
    await t.pumpAndSettle();
    expect(find.text('Yasaklı site · az önce · 3 deneme'), findsOneWidget);
    await t.tap(find.text('Kaydı sil'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sil'));
    await t.pumpAndSettle();
    expect(link.calls.any((c) => c.$1 == 'netguard.log.clear'), isTrue);
  });

  testWidgets('cihazın başında parolayla yönetici seçilir', (t) async {
    final link = FakeLink(manager: false, hasManager: false, unlocked: false);
    await show(t, link, local: true);
    expect(find.text('Yönetici seçilmemiş'), findsOneWidget);
    await t.tap(find.text('Aç'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'dogru');
    await t.pump();
    await t.tap(find.text('Aç').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Yönetici yap').first);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Yönetici yap'));
    await t.pumpAndSettle();
    expect(link.last('netguard.managers.set'), {'id': 'tel-1'});
    expect(link.calls.any((c) => c.$1 == 'netguard.rules.get'), isFalse);
  });

  testWidgets('sayfa kapanınca kilitlenir', (t) async {
    final link = FakeLink();
    GuardController(link).dispose();
    final c = GuardController(link);
    await c.refresh();
    c.dispose();
    await t.pump();
    expect(link.calls.last.$1, 'netguard.lock');
  });
}
