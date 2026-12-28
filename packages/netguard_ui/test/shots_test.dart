import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'fake_link.dart';

/// Ekran görüntüleri; yalnız elle bakmak için: `NETGUARD_SHOTS=1 flutter test --update-goldens`.
void main() {
  final skip = !Platform.environment.containsKey('NETGUARD_SHOTS');
  setUpAll(() async {
    if (skip) return;
    final root = Platform.environment['FLUTTER_ROOT']!;
    Future<ByteData> font(String f) async =>
        ByteData.sublistView(await File('$root/bin/cache/artifacts/material_fonts/$f').readAsBytes());
    await (FontLoader('Roboto')..addFont(font('Roboto-Regular.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(font('MaterialIcons-Regular.otf'))).load();
  });

  final list = {
    'seq': 4,
    'mode': 'list',
    'sites': [
      {'site': 'youtube.com', 'action': 'block', 'name': 'YouTube'},
      {'site': 'xn--rnek-4qa.com', 'action': 'block'},
    ],
  };
  final full = {
    'seq': 9,
    'mode': 'allowlist',
    'sites': [
      {'site': 'wikipedia.org', 'action': 'allow'},
    ],
    'schedules': [
      {
        'id': 's',
        'name': 'Uyku',
        'days': [1, 2, 3, 4, 5],
        'from': '22:00',
        'to': '07:00',
        'action': 'closed',
      },
      {
        'id': 't',
        'days': [6, 7],
        'from': '14:00',
        'to': '16:00',
        'action': 'allow',
        'sites': ['youtube.com', 'youtu.be'],
        'profile': 'c',
      },
    ],
    'passes': [
      {
        'id': 'p',
        'action': 'allow',
        'sites': ['tiktok.com'],
        'until': '2099-01-01T18:30:00Z',
        'from': '2026-01-01T18:00:00Z',
      },
    ],
    'profiles': [
      {'id': 'c', 'name': 'Çocuk', 'link': 'kid:1', 'mode': 'allowlist'},
    ],
  };
  final pages = <String, (FakeLink, bool)>{
    'full': (
      FakeLink(
        list: full,
        features: allFeatures,
        profile: 'c',
        people: [
          {'id': 'kid:1', 'name': 'Ali', 'kid': true},
        ],
        log: [
          for (final (site, n) in [('m.youtube.com', 14), ('tiktok.com', 9), ('oyun.com', 4), ('i.ytimg.com', 2)])
            {'site': site, 'reason': 'allowlist', 'count': n, 'at': '2026-01-05T09:00:00Z'},
        ],
      ),
      false,
    ),
    'english': (FakeLink(list: full, features: allFeatures), false),
    'manager': (FakeLink(list: list), false),
    'locked': (FakeLink(unlocked: false), false),
    'local': (FakeLink(manager: false), true),
  };
  for (final MapEntry(key: name, value: (link, local)) in pages.entries) {
    testWidgets(name, skip: skip, (t) async {
      guardLanguage = name == 'english' ? GuardLanguage.en : GuardLanguage.tr;
      t.view
        ..physicalSize = const Size(412, 1150)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = GuardController(link, local: local);
      addTearDown(c.dispose);
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [GuardView(controller: c, name: 'Çalışma PC')],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> shot(String n) => expectLater(find.byType(MaterialApp), matchesGoldenFile('../build/shots/$n.png'));
      await shot(name);
      if (name != 'full') return;
      for (final (title, n) in [
        ('Siteler', 'sites'),
        ('Zaman', 'time'),
        ('Kişiler', 'people'),
        ('Koruma ve yönetim', 'manage'),
        ('Süreli izin ver', 'pass'),
      ]) {
        await openTab(t, title);
        if (n == 'pass') await openTab(t, 'Özel süre');
        await shot(n);
        await backHome(t);
      }
      t.view.physicalSize = const Size(1000, 800);
      await t.pumpAndSettle();
      await shot('wide');
      await openTab(t, 'Koruma ve yönetim');
      await shot('wide_manage');
    });
  }
}
