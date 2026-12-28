import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';
import 'package:netguard_ui/src/check.dart';
import 'package:netguard_ui/src/profiles.dart';

import 'fake_link.dart';

/// Saatler, süreli izin, profiller ve yalnız izinliler kipi.
void main() {
  Future<FakeLink> show(WidgetTester t, FakeLink link) async {
    t.view
      ..physicalSize = const Size(420, 2400)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = GuardController(link);
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [GuardView(controller: c)]),
        ),
      ),
    );
    await t.pumpAndSettle();
    return link;
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  Map<String, Object?> only(FakeLink link, String field) => {...((link.list[field]! as List).single as Map)};
  final people = [
    {'id': 'kid:1', 'name': 'Ali', 'kid': true},
    {'id': 'account:2', 'name': 'Anne'},
  ];

  testWidgets('eski motorda yeni bölümler görünmez', (t) async {
    await show(t, FakeLink());
    for (final s in ['Zaman', 'Süreli izin ver', 'Kişiler', 'Neden kapalı?']) {
      expect(find.text(s), findsNothing);
    }
    await openTab(t, 'Siteler');
    expect(find.text('Yalnız izinliler'), findsNothing);
    await backHome(t);
    await openTab(t, 'Koruma ve yönetim');
    expect(find.text('Kuralı aşmayı önle'), findsNothing);
    expect(find.text('Yönetici ve yedek'), findsOneWidget);
  });

  testWidgets('uyku saati eklenir, düzenlenir ve silinir', (t) async {
    final link = await show(t, FakeLink(features: allFeatures));
    await openTab(t, 'Zaman');
    await tap(t, 'Saat ekle');
    await t.enterText(find.byType(TextField), 'Uyku');
    await tap(t, 'Cum');
    await tap(t, 'Kaydet');
    final s = only(link, 'schedules');
    expect(s..remove('id'), {
      'name': 'Uyku',
      'days': [1, 2, 3, 4],
      'from': '22:00',
      'to': '07:00',
      'action': 'closed',
    });
    expect(find.textContaining('Pzt, Sal, Çar, Per, 22:00–07:00 (ertesi gün)'), findsOneWidget);
    await tap(t, 'Uyku');
    await tap(t, 'Seçilen siteler kapalı');
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Kaydet')).onPressed, isNull);
    await tap(t, 'Ekle');
    await tap(t, 'YouTube');
    await tap(t, 'Ekle');
    await tap(t, 'Kaydet');
    expect(only(link, 'schedules')['sites'], containsAll(['youtube.com', 'youtu.be']));
    expect(find.textContaining('YouTube kapalı'), findsOneWidget);
    await tap(t, 'Uyku');
    await tap(t, 'Sil');
    expect(link.list['schedules'], isEmpty);
  });

  testWidgets('süreli izin dakikayla gider, bitirilir', (t) async {
    final link = await show(t, FakeLink(features: allFeatures));
    await tap(t, 'Süreli izin ver');
    await tap(t, '1 saat');
    expect(only(link, 'passes')..remove('id'), {'action': 'allow', 'minutes': 60});
    expect(find.text('Süreli kural: Bütün siteler açık'), findsOneWidget);
    await openTab(t, 'Zaman');
    expect(find.text('Bütün siteler açık'), findsOneWidget);
    await tap(t, 'Bitir');
    expect(link.list['passes'], isEmpty);
  });

  testWidgets('süresi dolan izin görünmez', (t) async {
    await show(
      t,
      FakeLink(
        features: allFeatures,
        list: {
          'seq': 1,
          'mode': 'list',
          'sites': <Object?>[],
          'passes': [
            {'id': 'p', 'action': 'allow', 'from': '2020-01-01T00:00:00Z', 'until': '2020-01-01T01:00:00Z'},
          ],
        },
      ),
    );
    await openTab(t, 'Zaman');
    expect(find.text('Bitir'), findsNothing);
  });

  testWidgets('çocuk profili kişiye bağlanır; aynı kişi ikinci profile konmaz', (t) async {
    final link = await show(t, FakeLink(features: allFeatures, people: people));
    await openTab(t, 'Kişiler');
    await tap(t, 'Kişi ekle');
    await tap(t, 'Çocuk');
    await tap(t, 'Ali');
    await tap(t, 'İzinli site ekle');
    await t.enterText(find.byType(TextField).last, 'okul.com');
    await t.pump();
    await tap(t, 'Ekle');
    await tap(t, 'Kaydet');
    expect(only(link, 'profiles')..remove('id'), {
      'name': 'Çocuk',
      'link': 'kid:1',
      'mode': 'allowlist',
      'sites': [
        {'site': 'okul.com', 'action': 'allow'},
      ],
    });
    expect(find.text('Ali · Yalnız izinliler'), findsOneWidget);
    await tap(t, 'Kişi ekle');
    expect(find.text('Başka bir profilde'), findsOneWidget);
  });

  test('profil silinince ona ait kurallar da gider', () {
    final list = GuardList({
      'seq': 1,
      'mode': 'list',
      'sites': <Object?>[],
      'schedules': [
        {'id': 'a', 'profile': 'c'},
        {'id': 'b'},
      ],
      'passes': [
        {'id': 'p', 'profile': 'c', 'until': '2020-01-01T01:00:00Z'},
      ],
      'profiles': [
        {'id': 'c', 'name': 'Çocuk'},
      ],
    });
    final next = list.next(removeProfile(list, 'c'), 2);
    expect([for (final s in next.schedules) s.id], ['b']);
    expect(next.json['passes'], isEmpty);
    expect(next.json['profiles'], isEmpty);
  });

  testWidgets('kayıttan izin verilir: kişinin profiline', (t) async {
    final link = await show(
      t,
      FakeLink(
        features: allFeatures,
        profile: 'c',
        list: {
          'seq': 1,
          'mode': 'list',
          'sites': <Object?>[],
          'profiles': [
            {'id': 'c', 'name': 'Çocuk', 'link': 'kid:1', 'mode': 'allowlist'},
          ],
        },
        log: [
          {'site': 'cdn.okul.com', 'reason': 'allowlist', 'count': 1, 'at': '2026-01-01T00:00:00Z'},
          {'site': 'oyun.com', 'reason': 'site', 'count': 1, 'at': '2026-01-01T00:00:00Z'},
        ],
      ),
    );
    await tap(t, 'Listeyi aç');
    expect(find.text('İzin ver'), findsOneWidget);
    await tap(t, 'İzin ver');
    expect(find.text('İzinli'), findsOneWidget);
    expect((only(link, 'profiles')['sites']! as List).single['site'], 'cdn.okul.com');
    expect(link.list['sites'], isEmpty);
  });

  testWidgets('site neden kapalı', (t) async {
    final link = await show(
      t,
      FakeLink(
        features: allFeatures,
        list: {
          'seq': 1,
          'mode': 'list',
          'sites': <Object?>[],
          'schedules': [
            {
              'id': 's',
              'name': 'Uyku',
              'days': [1, 2, 3, 4, 5],
              'from': '22:00',
              'to': '07:00',
              'action': 'closed',
            },
          ],
        },
      ),
    );
    link.checked = {'site': 'x.com', 'block': true, 'reason': 'schedule', 'rule': 's'};
    await tap(t, 'Neden kapalı?');
    await t.enterText(find.byType(TextField), 'x.com');
    await t.pump();
    await tap(t, 'Bak');
    expect(find.text('Kapalı: saat kuralı. Uyku: Hafta içi, 22:00–07:00 (ertesi gün)'), findsOneWidget);
  });

  testWidgets('aşma önlemleri', (t) async {
    final link = await show(t, FakeLink(features: allFeatures));
    await openTab(t, 'Koruma ve yönetim');
    await tap(t, 'VPN ve vekil sitelerini kapat');
    expect(link.list['protect'], {'browsers': true, 'vpn': true});
    await tap(t, 'Tarayıcıların kendi DNS’ini kapat');
    expect(link.list['protect'], {'browsers': false, 'vpn': true});
  });

  test('her nedenin metni var', () {
    final list = GuardList({'seq': 1, 'mode': 'list', 'sites': <Object?>[]});
    for (final r in ['', 'system', 'site', 'closed', 'allowlist', 'schedule', 'pass', 'dns', 'vpn', 'yeni']) {
      for (final b in [true, false]) {
        final s = checkText(list, GuardCheck({'site': 'a.com', 'block': b, 'reason': r, 'rule': 'a.com'}));
        expect(s, isNotEmpty);
        if (r == '' || r == 'site' || r == 'pass' || r == 'yeni') expect(s, startsWith(b ? 'Kapalı' : 'Açık'));
      }
    }
  });
}
