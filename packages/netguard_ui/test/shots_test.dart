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
  final pages = <String, (FakeLink, bool)>{
    'manager': (FakeLink(list: list), false),
    'locked': (FakeLink(unlocked: false), false),
    'local': (FakeLink(manager: false), true),
  };
  for (final MapEntry(key: name, value: (link, local)) in pages.entries) {
    testWidgets(name, skip: skip, (t) async {
      t.view
        ..physicalSize = const Size(412, 1100)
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
              children: [GuardView(controller: c)],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('../build/shots/$name.png'));
    });
  }
}
