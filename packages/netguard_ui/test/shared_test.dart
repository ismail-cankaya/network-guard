import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'engine.dart';
import 'fake_link.dart';

class _Peers implements GuardPeers {
  _Peers(this.links, this.store);
  final Map<String, FakeLink> links;
  final GuardStore store;
  @override
  List<({String id, String name})> get others => [for (final id in links.keys) (id: id, name: 'Cihaz $id')];
  @override
  GuardController open(String id) => GuardController(links[id]!, id: id, store: store);
}

const _offline = GuardException(GuardException.offline, 'Bağlantı yok');

/// Bekleyen değişiklikler, ortak kurallar, yedek yönetici.
void main() {
  String sites(FakeLink l) => [for (final s in l.list['sites']! as List) (s as Map)['site']].join(' ');

  group('bekleyen değişiklikler', () {
    test('kapanınca saklanır, cihaz dönünce açılınca gider', () async {
      final link = FakeLink(), store = MemoryStore();
      final c = GuardController(link, id: 'a', store: store);
      await c.refresh();
      link.fail = _offline;
      await expectLater(c.edit(GuardEdit.site(const GuardSite('x.com'))), throwsA(isA<GuardException>()));
      expect(c.delivery, GuardDelivery.pending);
      c.dispose();
      await pumpEventQueue();
      expect(store.values['pending.a'], contains('x.com'));

      link
        ..fail = null
        ..unlocked = false;
      final again = GuardController(link, id: 'a', store: store);
      addTearDown(again.dispose);
      await again.refresh();
      expect((again.waitingCount, sites(link)), (1, ''));
      await again.unlock('dogru');
      expect((again.waiting, sites(link)), (false, 'x.com'));
      await pumpEventQueue();
      expect(store.values, isEmpty);
    });

    test('bağlantı geri gelince kendiliğinden gider', () async {
      final link = FakeLink();
      final c = GuardController(link);
      addTearDown(c.dispose);
      await c.refresh();
      link.fail = _offline;
      await expectLater(c.edit(GuardEdit.mode(GuardMode.closed)), throwsA(isA<GuardException>()));
      link.fail = null;
      link.events.add(null);
      await pumpEventQueue();
      expect((c.waiting, link.list['mode']), (false, 'closed'));
    });

    test('bozuk kayıt yeni değişikliği engellemez', () async {
      for (final bad in ['{yarım', '{}', '[1]', '[{"field":"mode"}]']) {
        final link = FakeLink(), store = MemoryStore()..values['pending.a'] = bad;
        final c = GuardController(link, id: 'a', store: store);
        addTearDown(c.dispose);
        await c.refresh();
        await c.edit(GuardEdit.site(const GuardSite('x.com')));
        await pumpEventQueue();
        expect((c.waiting, sites(link), store.values.isEmpty), (false, 'x.com', true), reason: bad);
      }
    });

    test('bir saatten uzun bekleyen süreli izin gitmez, ötekiler gider', () async {
      final store = MemoryStore();
      Map<String, Object?> at(GuardEdit e, int minutes) => {
        ...e.toJson(),
        'since': DateTime.now().subtract(Duration(minutes: minutes)).toUtc().toIso8601String(),
      };
      store.values['pending.a'] = jsonEncode([
        at(GuardEdit.pass(const GuardPass(id: 'eski', minutes: 30)), 90),
        at(GuardEdit.pass(const GuardPass(id: 'yeni', minutes: 30)), 5),
        at(GuardEdit.site(const GuardSite('x.com')), 9000),
      ]);
      final link = FakeLink();
      final c = GuardController(link, id: 'a', store: store);
      addTearDown(c.dispose);
      await c.refresh();
      await pumpEventQueue();
      expect([for (final p in link.list['passes']! as List) (p as Map)['id']], ['yeni']);
      expect(sites(link), 'x.com');
    });

    test('görev başkasına geçtiyse silinir', () async {
      final store = MemoryStore();
      store.values['pending.a'] = jsonEncode([
        {...GuardEdit.mode(GuardMode.closed).toJson(), 'since': '2026-01-01T00:00:00Z'},
      ]);
      final c = GuardController(FakeLink(manager: false), id: 'a', store: store);
      addTearDown(c.dispose);
      await c.refresh();
      await pumpEventQueue();
      expect((c.waiting, store.values.length), (false, 0));
    });

    test('cihaz kabul etmezse neden görünür, sonraki değişiklikler takılmaz', () async {
      final link = FakeLink();
      final c = GuardController(link);
      addTearDown(c.dispose);
      await c.refresh();
      link.fail = const GuardException('update_required', 'Eski');
      await c.queue([GuardEdit.mode(GuardMode.closed)]);
      expect((c.waiting, c.rejected?.message), (false, 'Eski'));
      link.fail = null;
      await c.queue([GuardEdit.site(const GuardSite('x.com'))]);
      expect((c.rejected, sites(link)), (null, 'x.com'));
    });
  });

  group('ortak kurallar', () {
    late FakeLink a, b, d;
    late MemoryStore store;
    setUp(() {
      a = FakeLink(features: allFeatures);
      b = FakeLink(features: allFeatures);
      d = FakeLink(features: allFeatures, unlocked: false);
      store = MemoryStore();
    });

    Future<void> show(WidgetTester t) async {
      t.view
        ..physicalSize = const Size(420, 2600)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = GuardController(a, id: 'a', store: store);
      addTearDown(c.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                GuardView(key: UniqueKey(), controller: c, peers: _Peers({'b': b, 'd': d}, store)),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final share = c.edited; // sayfa ortaklığı kurdu
      expect(share, isNotNull);
      addTearDown(() => t.pumpWidget(const SizedBox()));
    }

    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> add(WidgetTester t, String name) async {
      await openTab(t, 'Koruma ve yönetim');
      await tap(t, find.text('Aynı kuralları alacak cihaz ekle'));
      await tap(t, find.text(name));
    }

    testWidgets('bugünkü ve sonraki değişiklikler gider, profiller gitmez', (t) async {
      a.list = {
        'seq': 4,
        'mode': 'list',
        'sites': [
          {'site': 'x.com', 'action': 'block'},
        ],
        'schedules': [
          {
            'id': 's',
            'days': [1],
            'from': '10:00',
            'to': '11:00',
            'action': 'closed',
          },
          {
            'id': 'k',
            'days': [1],
            'from': '10:00',
            'to': '11:00',
            'action': 'closed',
            'profile': 'c',
          },
        ],
        'profiles': [
          {'id': 'c', 'name': 'Çocuk'},
        ],
      };
      b.list = {
        'seq': 9,
        'mode': 'free',
        'sites': [
          {'site': 'kendi.com', 'action': 'block'},
        ],
      };
      await show(t);
      await add(t, 'Cihaz b');
      expect(sites(b), 'kendi.com x.com');
      expect((b.list['mode'], b.list['profiles']), ('list', null));
      expect([for (final s in b.list['schedules']! as List) (s as Map)['id']], ['s']);
      await backHome(t);
      await openTab(t, 'Siteler');
      await tap(t, find.text('Bütün siteler kapalı'));
      await tap(t, find.text('Kapat'));
      expect((a.list['mode'], b.list['mode']), ('closed', 'closed'));

      // Ayrılınca gitmez; seçim saklanır.
      await backHome(t);
      await openTab(t, 'Koruma ve yönetim');
      await tap(t, find.byTooltip('Cihaz b: ayır'));
      await tap(t, find.text('Ayır'));
      await backHome(t);
      await openTab(t, 'Siteler');
      await tap(t, find.text('Serbest'));
      expect((a.list['mode'], b.list['mode'], store.values.length), ('free', 'closed', 0));
    });

    testWidgets('açılmamış cihazda bekler, onayla gider; sayfa yeniden açılınca hatırlanır', (t) async {
      await show(t);
      await add(t, 'Cihaz d');
      await backHome(t);
      await openTab(t, 'Siteler');
      await tap(t, find.text('Serbest'));
      expect((a.list['mode'], d.list['mode']), ('free', 'list'));
      await backHome(t);
      await openTab(t, 'Koruma ve yönetim');
      expect(find.textContaining('değişiklik bekliyor; göndermek için onay gerekir'), findsOneWidget);

      await backHome(t);
      await show(t);
      await openTab(t, 'Koruma ve yönetim');
      expect(find.text('Cihaz d'), findsOneWidget);
      expect(find.textContaining('değişiklik bekliyor'), findsOneWidget);
      await tap(t, find.text('Gönder'));
      await t.enterText(find.byType(TextField), 'dogru');
      await t.pump();
      await tap(t, find.text('Aç'));
      expect(d.list['mode'], 'free');
      expect(find.textContaining('değişiklik bekliyor'), findsNothing);
    });

    testWidgets('kapalı cihaz', (t) async {
      d.fail = _offline;
      await show(t);
      await add(t, 'Cihaz d');
      expect(find.textContaining('değişiklik bekliyor'), findsOneWidget);
      expect(find.text('Gönder'), findsNothing);
    });
  });

  group('yedek yönetici', () {
    test('gerçek motorda kuralları değiştirir ve görevi devralır', () async {
      final engine = await TestEngine.start();
      addTearDown(engine.stop);
      Future<GuardController> open(EngineLink l, {bool local = false}) async {
        final c = GuardController(l, local: local);
        addTearDown(c.dispose);
        await c.refresh();
        await c.unlock('dogru');
        return c;
      }

      await (await open(await engine.local(), local: true)).setManager('tel-1');
      final first = await open(await engine.phone());
      await first.setBackup('tel-2');
      final second = await open(await engine.phone('tel-2'));
      expect((second.status!.manager, second.status!.backup), (true, true));
      await second.edit(GuardEdit.site(const GuardSite('x.com')));
      await first.refresh();
      expect(first.list!.sites.single.site, 'x.com');
      await expectLater(second.removeManager('tel-1'), throwsA(isA<GuardException>()));
      await second.setManager('tel-2');
      await first.refresh();
      expect((second.status!.backup, first.status!.manager, first.list), (false, false, null));
    });
  });
}
