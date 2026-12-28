import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';
import 'package:netguard_ui/src/texts.dart';

import 'fake_link.dart';

/// 1.2 düzeni: başlıklar, cihaz adı, bekleyenler ve özel süre.
void main() {
  Future<GuardController> show(
    WidgetTester t,
    FakeLink link, {
    double width = 420,
    MemoryStore? store,
    VoidCallback? onRetry,
  }) async {
    t.view
      ..physicalSize = Size(width, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = GuardController(link, id: 'pc', store: store);
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [GuardView(controller: c, name: 'Çalışma PC', bar: const Text('ÇUBUK'), onRetry: onRetry)],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return c;
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Map<String, Object?> list() => {
    'seq': 1,
    'mode': 'list',
    'sites': [
      {
        'site': 'youtube.com',
        'action': 'block',
        'name': 'YouTube',
        'with': ['youtu.be'],
      },
    ],
    'profiles': [
      {'id': 'c', 'name': 'Ece', 'link': 'kid:1'},
    ],
  };

  testWidgets('telefonda başlık kendi sayfasını açar; çubuk üstünde durur, değişiklik cihazıyla yazılır', (t) async {
    final link = FakeLink(features: allFeatures);
    await show(t, link);
    expect(find.text('ÇUBUK'), findsNothing); // ilk sayfanınkini uygulama koyar
    await openTab(t, 'Siteler');
    expect(find.text('ÇUBUK'), findsOneWidget);
    await tap(t, find.text('Serbest'));
    expect(link.list['mode'], 'free');
    expect(find.text('Çalışma PC: Serbest'), findsOneWidget);
  });

  testWidgets('geniş pencerede başlıklar sekmedir', (t) async {
    await show(t, FakeLink(features: allFeatures, list: list()), width: 1100);
    expect(find.text('İnternet nasıl çalışsın?'), findsNothing);
    await tap(t, find.text('Kişiler'));
    expect(find.text('ÇUBUK'), findsNothing); // aynı sayfada kalır
    await tap(t, find.text('Geri kalan herkes'));
    expect(find.text('İnternet nasıl çalışsın?'), findsOneWidget);
    expect(find.text('Yasaklı siteler'), findsOneWidget);
    await tap(t, find.text('Zaman'));
    expect(find.text('Haftalık saatler'), findsOneWidget);
    await tap(t, find.text('Koruma ve yönetim'));
    expect(find.text('Kuralı aşmayı önle'), findsOneWidget);
    expect(find.text('Yönetici ve yedek'), findsOneWidget);
  });

  testWidgets('telefonda geri kalan herkes, siteleri açar', (t) async {
    await show(t, FakeLink(features: allFeatures, list: list()));
    await openTab(t, 'Kişiler');
    await tap(t, find.text('Geri kalan herkes'));
    expect(find.text('İnternet nasıl çalışsın?'), findsOneWidget);
  });

  testWidgets('özel süre, site ve kişi seçilir; yasak da verilir', (t) async {
    final link = FakeLink(features: allFeatures, list: list());
    await show(t, link);
    await tap(t, find.text('Süreli izin ver'));
    await tap(t, find.text('Kapalı olsun'));
    await tap(t, find.widgetWithText(FilterChip, 'YouTube'));
    await tap(t, find.text('Ece'));
    await tap(t, find.text('Özel süre'));
    await tap(t, find.byTooltip('Saat: artır'));
    await tap(t, find.byTooltip('Dakika: artır'));
    await tap(t, find.text('2 saat 5 dakika kapalı'));
    expect({...((link.list['passes']! as List).single as Map)}..remove('id'), {
      'action': 'block',
      'sites': ['youtube.com', 'youtu.be'],
      'profile': 'c',
      'minutes': 125,
    });
    expect(find.textContaining('Çalışma PC: YouTube kapalı, 2 saat 5 dakika'), findsOneWidget);
  });

  testWidgets('özel süre bir günü aşmaz', (t) async {
    final link = FakeLink(features: allFeatures);
    await show(t, link);
    await tap(t, find.text('Süreli izin ver'));
    await tap(t, find.text('Özel süre'));
    await tap(t, find.byTooltip('Gün: artır'));
    await tap(t, find.byTooltip('Gün: artır'));
    await tap(t, find.byTooltip('Saat: artır'));
    await tap(t, find.text('1 gün açık'));
    expect((link.list['passes']! as List).single['minutes'], 24 * 60);
  });

  testWidgets('listede olmayan siteye de süreli izin verilir', (t) async {
    final link = FakeLink(features: allFeatures);
    await show(t, link);
    await tap(t, find.text('Süreli izin ver'));
    await tap(t, find.text('Başka site'));
    await t.enterText(find.byType(TextField), 'okul.com');
    await t.pump();
    await tap(t, find.text('Ekle'));
    await tap(t, find.text('30 dakika'));
    final p = (link.list['passes']! as List).single as Map;
    expect(p['sites'], ['okul.com']);
    expect(p['minutes'], 30);
    expect(link.list['sites'], isEmpty);
  });

  testWidgets('cihaz kapalıyken bekleyenler görünür, tek tek vazgeçilir', (t) async {
    final store = MemoryStore();
    final first = FakeLink(features: allFeatures);
    final c = GuardController(first, id: 'pc', store: store);
    await c.refresh();
    first.fail = const GuardException(GuardException.offline, 'Bağlantı yok');
    await c.edit(GuardEdit.site(const GuardSite('tiktok.com', name: 'TikTok'))).catchError((Object _) {});
    await c.edit(GuardEdit.mode(GuardMode.free)).catchError((Object _) {});
    c.dispose();

    var retried = 0;
    final off = FakeLink()..fail = const GuardException(GuardException.offline, 'Bağlantı yok');
    final again = await show(t, off, store: store, onRetry: () => retried++);
    expect(find.text('Cihaza ulaşılamıyor'), findsOneWidget);
    expect(find.text('TikTok yasaklandı'), findsOneWidget);
    expect(find.text('Serbest'), findsOneWidget);
    await tap(t, find.text('Yeniden dene'));
    expect(retried, 1);
    await tap(t, find.text('Vazgeç').first);
    expect(find.text('TikTok yasaklandı'), findsNothing);
    expect(again.pending.single.$1.field, 'mode');
    expect(store.values.values.single, isNot(contains('tiktok')));
    await tap(t, find.text('Vazgeç'));
    expect(find.text('Gönderilmeyi bekleyen'), findsNothing);
    expect(store.values, isEmpty);
  });

  test('her değişikliğin anlatımı var', () {
    for (final e in [
      GuardEdit.mode(GuardMode.closed),
      GuardEdit.site(const GuardSite('a.com')),
      GuardEdit.site(const GuardSite('a.com', block: false)),
      GuardEdit.removeSite('a.com'),
      GuardEdit.schedule(const GuardSchedule(id: 's', days: [1], from: '10:00', to: '11:00')),
      const GuardEdit.item('schedules', 's', null),
      GuardEdit.pass(const GuardPass(id: 'p', sites: ['a.com'], minutes: 15)),
      const GuardEdit.item('passes', 'p', null),
      GuardEdit.profile(const GuardProfile(id: 'c', name: 'Ece')),
      const GuardEdit.item('profiles', 'c', null),
      GuardEdit.protect(const GuardProtect()),
    ]) {
      for (final l in [null, GuardList(list())]) {
        expect(editText(l, e), isNot(anyOf(isEmpty, 'Değişiklik')), reason: '${e.toJson()}');
      }
    }
  });
}
