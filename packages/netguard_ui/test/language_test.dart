import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';
import 'package:netguard_ui/src/managers.dart';

import 'fake_link.dart';

void main() {
  tearDown(() => guardLanguage = GuardLanguage.tr);

  /// Ekrandaki Türkçe harfli metinler.
  List<String> turkish(WidgetTester t) => [
    for (final w in t.widgetList<Text>(find.byType(Text, skipOffstage: false)))
      if ((w.data ?? '').contains(RegExp('[çğışöüÇĞİŞÖÜ]'))) w.data!,
  ];

  testWidgets('İngilizcede sayfada ve alt sayfalarda Türkçe metin kalmaz; dar ekranda taşmaz', (t) async {
    t.view
      ..physicalSize = const Size(360, 4000)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    guardLanguage = GuardLanguage.en;
    final link = FakeLink(
      features: allFeatures,
      ownPassword: true,
      health: const {'active': false, 'problem': 'private_dns'},
      list: {
        'seq': 3,
        'mode': 'list',
        'sites': [
          {'site': 'youtube.com', 'action': 'block', 'name': 'YouTube'},
          {'site': 'x.com', 'action': 'allow'},
        ],
        'schedules': [
          {
            'id': 's',
            'days': [1, 2, 3, 4, 5],
            'from': '22:00',
            'to': '07:00',
            'action': 'closed',
          },
        ],
        'passes': [
          {'id': 'p', 'action': 'allow', 'minutes': 90},
        ],
      },
    );
    final c = GuardController(link, own: true);
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [GuardView(controller: c, onSetup: () async {})],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(turkish(t), isEmpty);
    void pop() => t.state<NavigatorState>(find.byType(Navigator)).pop();
    for (final (page, rows) in [
      ('', ['Give a timed pass', 'Block a site', 'Open the list', 'Why blocked?']),
      ('Sites', ['Add allowed site']),
      ('Time', ['Add a timed pass or block', 'Add hours', 'Weekdays, 22:00–07:00 (next day)']),
      ('People', ['Add person']),
      ('Protection and management', ['Manager and backup', 'Audit log', 'Change parent password']),
    ]) {
      if (page.isNotEmpty) await openTab(t, page);
      expect(turkish(t), isEmpty, reason: page);
      for (final row in rows) {
        await t.tap(find.text(row).last);
        await t.pumpAndSettle();
        expect(turkish(t), isEmpty, reason: '$page $row');
        pop();
        await t.pumpAndSettle();
      }
      if (page.isNotEmpty) await backHome(t);
    }
  });

  testWidgets('kendi uygulaması görevi sorup bırakır', (t) async {
    t.view
      ..physicalSize = const Size(420, 2500)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final link = FakeLink();
    final c = GuardController(link, own: true);
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [GuardView(controller: c)]),
        ),
      ),
    );
    await t.pumpAndSettle();
    await openTab(t, 'Koruma ve yönetim');
    await t.tap(find.text('Kuralları bu cihaz gönderiyor'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bırak'));
    await t.pumpAndSettle();
    expect(link.calls.map((x) => x.$1), isNot(contains('netguard.managers.remove')));
    await t.tap(find.widgetWithText(FilledButton, 'Bırak'));
    await t.pumpAndSettle();
    expect(link.calls.map((x) => x.$1), contains('netguard.managers.remove'));
  });

  testWidgets('kendi uygulaması yönetirken Uzaktan Kontrol yönetici değiştirmez', (t) async {
    final c = GuardController(FakeLink(manager: false)..byApp = true, local: true);
    addTearDown(c.dispose);
    await c.refresh();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ManagersView(controller: c)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Uygulama'), findsOneWidget);
    expect(find.text('Tablet'), findsOneWidget);
    expect(find.textContaining('oradan değiştirin'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
  });
}
