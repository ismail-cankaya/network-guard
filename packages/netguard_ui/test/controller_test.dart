import 'package:flutter_test/flutter_test.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'engine.dart';

/// Ekranın denetleyicisi gerçek motor çekirdeğine karşı.
void main() {
  late TestEngine engine;
  setUp(() async => engine = await TestEngine.start());
  tearDown(() => engine.stop());

  Future<GuardController> open(EngineLink link, {bool local = false}) async {
    final c = GuardController(link, local: local);
    addTearDown(c.dispose);
    await c.refresh();
    return c;
  }

  Future<GuardController> manager() async {
    final here = await open(await engine.local(), local: true);
    await here.unlock('dogru');
    await here.setManager('tel-1');
    final c = await open(await engine.phone());
    await c.unlock('dogru');
    return c;
  }

  String sites(GuardController c) => [for (final s in c.list!.sites) s.site].join(' ');

  test('yönetici seçilmeden kural yok, seçilince var', () async {
    final before = await open(await engine.phone());
    expect((before.status!.hasManager, before.status!.manager), (false, false));
    await expectLater(before.unlock('yanlis'), throwsA(isA<GuardException>()));
    expect(before.unlocked, isFalse);

    final c = await manager();
    expect((c.status!.manager, c.unlocked, c.list!.seq), (true, true, 0));
    final other = await open(await engine.phone('tel-2'));
    await other.unlock('dogru');
    expect((other.status!.hasManager, other.status!.manager, other.list), (true, false, null));
  });

  test('site eklenir, uygulanır, çıkarılır', () async {
    final c = await manager();
    await c.edit(GuardEdit.site(const GuardSite('youtube.com', name: 'YouTube', withSites: ['youtu.be'])));
    expect((sites(c), c.list!.seq, c.delivery), ('youtube.com', 1, GuardDelivery.applied));
    expect(c.list!.sites.single.withSites, ['youtu.be']);
    await c.edit(GuardEdit.mode(GuardMode.closed));
    await c.edit(GuardEdit.removeSite('youtube.com'));
    expect((sites(c), c.list!.mode, c.list!.seq), ('', GuardMode.closed, 3));
  });

  test('cihazda daha yeni liste varsa değişiklik onun üstüne yapılır', () async {
    final c = await manager();
    final same = await open(await engine.phone());
    await same.unlock('dogru');
    await c.edit(GuardEdit.site(const GuardSite('a.com')));
    // Olay gelmeden önceki eski görüntüyle de çalışmalı.
    await Future.wait([
      c.edit(GuardEdit.site(const GuardSite('b.com'))),
      same.edit(GuardEdit.site(const GuardSite('c.com'))),
    ]);
    await c.refresh();
    expect(sites(c).split(' ').toSet(), {'a.com', 'b.com', 'c.com'});
  });

  test('bağlantı yokken bekler, gelince gider', () async {
    final c = await manager();
    final link = c.link as EngineLink;
    link.offline = true;
    await expectLater(c.edit(GuardEdit.site(const GuardSite('a.com'))), throwsA(isA<GuardException>()));
    await expectLater(c.edit(GuardEdit.site(const GuardSite('b.com'))), throwsA(isA<GuardException>()));
    await expectLater(c.edit(GuardEdit.removeSite('a.com')), throwsA(isA<GuardException>()));
    expect((sites(c), c.delivery, c.list!.seq), ('b.com', GuardDelivery.pending, 0));
    link.offline = false;
    await c.flush();
    expect((sites(c), c.delivery, c.list!.seq), ('b.com', GuardDelivery.applied, 1));
  });

  test('reddedilen değişiklik geri alınır', () async {
    final c = await manager();
    await expectLater(
      c.edit(const GuardEdit.set('gelecek', 1)),
      throwsA(isA<GuardException>().having((e) => e.reason, 'neden', 'update_required')),
    );
    expect((c.waiting, c.list!.json.containsKey('gelecek')), (false, false));
  });

  test('görev devredilir', () async {
    final c = await manager();
    await c.edit(GuardEdit.site(const GuardSite('a.com')));
    expect([for (final d in await c.devices()) (d.name, d.role)], [('Telefon', 'manager'), ('Tablet', '')]);
    await c.setManager('tel-2');
    expect((c.status!.manager, c.list), (false, null));
    final next = await open(await engine.phone('tel-2'));
    await next.unlock('dogru');
    expect(sites(next), 'a.com');
  });

  test('kayıt okunur ve silinir', () async {
    final c = await manager();
    expect(await c.log(), isEmpty);
    await c.clearLog();
  });

  test('yalnız izinliler, saat, süreli izin ve profil gerçek motorda', () async {
    final c = await manager();
    await c.editAll([
      GuardEdit.mode(GuardMode.allowlist),
      GuardEdit.site(const GuardSite('okul.com', block: false)),
      GuardEdit.schedule(
        const GuardSchedule(
          id: 's',
          days: [1, 2, 3, 4, 5, 6, 7],
          from: '00:00',
          to: '00:00',
          action: 'block',
          sites: ['oyun.com'],
        ),
      ),
      GuardEdit.profile(const GuardProfile(id: 'c', name: 'Çocuk', link: 'kid:1', mode: GuardMode.closed)),
    ]);
    Future<(bool, String)> ask(String s) async => switch (await c.check(s)) {
      final r => (r.block, r.reason),
    };
    expect(await ask('a.okul.com'), (false, 'site'));
    expect(await ask('oyun.com'), (true, 'schedule'));
    expect(await ask('example.com'), (true, 'allowlist'));
    await c.edit(GuardEdit.pass(const GuardPass(id: 'p', sites: ['example.com'], minutes: 30)));
    expect(await ask('example.com'), (false, 'pass'));
    final until = c.list!.passes(DateTime.now()).single.until!;
    expect(until.difference(DateTime.now()).inMinutes, inInclusiveRange(28, 30));

    // Çocuk ekrana geçince onun profili; süreli izin herkes için olduğundan sürer.
    final bridge = await engine.link({'bridge': true});
    await bridge.raw('netguard.person', {
      'people': [
        {'id': 'kid:1', 'name': 'Ali', 'kid': true},
      ],
      'current': ['kid:1'],
    });
    await c.refresh();
    expect((c.profile, c.people.single.name), ('c', 'Ali'));
    expect(await ask('okul.com'), (true, 'closed'));
    expect(await ask('example.com'), (false, 'pass'));
    await c.edit(
      GuardEdit.profile(const GuardProfile(id: 'c', name: 'Çocuk', link: 'kid:1', mode: GuardMode.allowlist)),
    );
    await c.allow('ders.com');
    expect(c.list!.profiles.single.sites.single.site, 'ders.com');
    expect(await ask('ders.com'), (false, 'site'));
  });

  test('önlemler gerçek motorda', () async {
    final c = await manager();
    await c.edit(GuardEdit.protect(const GuardProtect(vpn: true)));
    expect((await c.check('nordvpn.com')).reason, 'vpn');
    expect((await c.check('dns.google')).reason, 'dns');
  });
}
