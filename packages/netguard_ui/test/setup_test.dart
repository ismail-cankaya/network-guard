import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'fake_link.dart';

class FakeInstaller implements GuardInstaller {
  FakeInstaller(this.now);
  GuardSetup? now;
  Completer<GuardSetupResult>? running;

  @override
  Future<GuardSetup?> state() async => now;
  @override
  Future<GuardSetupResult> install() => (running = Completer()).future;
}

void main() {
  test('sürüm karşılaştırma', () {
    bool old(String have, String want) => GuardSetup(wanted: want, installed: have).outdated;
    expect(old('0.8.0', '0.10.0'), isTrue);
    expect(old('0.8.0', '0.8.0'), isFalse);
    expect(old('1.0.0', '0.9.9'), isFalse);
    expect(old('dev', '0.8.0'), isTrue);
    expect(const GuardSetup(wanted: '1.0.0').outdated, isFalse);
  });

  Future<void> show(WidgetTester t, FakeLink link, GuardInstaller i, {bool local = true}) async {
    final c = GuardController(link, local: local);
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [GuardView(controller: c, installer: i)],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('kurulu değilken kurar ve sayfa açılır', (t) async {
    final link = FakeLink(state: 'absent', manager: false, hasManager: false);
    final i = FakeInstaller(const GuardSetup(wanted: '0.8.0', windows: true));
    await show(t, link, i);
    expect(find.text('Güvenlik ağı bu cihazda kurulu değil'), findsOneWidget);
    await t.tap(find.text('Kur'));
    await t.pumpAndSettle();
    expect(find.textContaining('geri yükleme noktası'), findsOneWidget);
    await t.tap(find.text('Kur').last);
    await t.pump();
    i.now = const GuardSetup(wanted: '0.8.0', running: true, percent: 40, windows: true);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(find.text('İndiriliyor: %40'), findsOneWidget);
    i.now = const GuardSetup(wanted: '0.8.0', installed: '0.8.0', windows: true);
    link.state = 'ready';
    i.running!.complete(GuardSetupResult.done);
    await t.pumpAndSettle();
    expect(find.textContaining('kurulu değil'), findsNothing);
    expect(find.text('Yönetici seçilmemiş'), findsOneWidget);
  });

  testWidgets('doğrulanamayan dosya söylenir, eski sürüm güncellenir', (t) async {
    final i = FakeInstaller(const GuardSetup(wanted: '0.8.0', installed: '0.7.0'));
    await show(t, FakeLink(), i);
    expect(find.text('Yeni sürüm var: 0.8.0'), findsOneWidget);
    await t.tap(find.text('Güncelle'));
    await t.pumpAndSettle();
    await t.tap(find.text('Güncelle').last);
    await t.pump();
    i.running!.complete(GuardSetupResult.untrusted);
    await t.pumpAndSettle();
    expect(find.textContaining('kurulmadı'), findsOneWidget);
    expect(find.text('Yeniden dene'), findsOneWidget);
  });

  testWidgets('uzaktaki sayfada ve güncelken görünmez', (t) async {
    await show(t, FakeLink(), FakeInstaller(const GuardSetup(wanted: '0.8.0')), local: false);
    expect(find.text('Kur'), findsNothing);
    await show(t, FakeLink(), FakeInstaller(const GuardSetup(wanted: '0.8.0', installed: '0.8.0')));
    expect(find.text('Güncelle'), findsNothing);
  });
}
