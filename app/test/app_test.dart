@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_app/src/app.dart';
import 'package:netguard_app/src/host.dart';
import 'package:netguard_app/src/line_link.dart';
import 'package:netguard_app/src/windows_host.dart';
import 'package:netguard_ui/netguard_ui.dart';

/// Gerçek kapı (`netguard-testengine --app`) ve yerine geçen bir `netguard.exe`: `app` satırları
/// kapıya taşır, `install` kurulu sayar.
class Engine {
  Engine._(this._p, this.dir, this.exe);
  final Process _p;
  final Directory dir;
  final String exe;

  static Future<Engine> start() async {
    final dir = await Directory.systemTemp.createTemp('netguard-app');
    final bin = Platform.environment['NETGUARD_TESTENGINE'];
    final args = ['--data', '${dir.path}/data', '--app'];
    await Directory('${dir.path}/data').create();
    final p = bin != null
        ? await Process.start(bin, args)
        : await Process.start('go', ['run', './cmd/netguard-testengine', ...args], workingDirectory: '..');
    p.stderr.drain<void>().ignore();
    final line = await p.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final port = line.substring(line.lastIndexOf(':') + 1);
    final exe = File('${dir.path}/netguard.exe');
    await exe.writeAsString('''
#!/bin/bash
cd "${dir.path}"
case "\$1" in
state) if [ -f installed ]; then i=true; v=1.1.0; else i=false; v=; fi
  echo "{\\"wanted\\":\\"1.1.0\\",\\"installed\\":\$i,\\"running\\":\$i,\\"version\\":\\"\$v\\"}" ;;
install) touch installed ;;
app) [ -f installed ] || exit 3
  exec 3<>/dev/tcp/127.0.0.1/$port
  cat <&3 &
  cat >&3
  kill %1 ;;
esac
''');
    await Process.run('chmod', ['+x', exe.path]);
    return Engine._(p, dir, exe.path);
  }

  WindowsHost host() => WindowsHost(exe: exe, settings: File('${dir.path}/settings/language'));

  Future<void> stop() async {
    await _p.stdin.close();
    await _p.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => _p.kill() ? 0 : 1);
    await dir.delete(recursive: true);
  }
}

class Fixed implements Host, LineTransport {
  Fixed(this.answers);
  final Map<String, Object?> answers;
  GuardLanguage? written;

  @override
  LineTransport get transport => this;
  @override
  GuardInstaller? get installer => null;
  @override
  Future<void> Function()? get setup => () async {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<GuardLanguage> readLanguage() async => GuardLanguage.tr;
  @override
  Future<void> writeLanguage(GuardLanguage l) async => written = l;
  @override
  Future<String> ask(String line) async {
    final m = jsonDecode(line) as Map;
    return jsonEncode({'v': 1, 'id': m['id'], ...answers[m['method']] as Map});
  }
}

void main() {
  tearDown(() => guardLanguage = GuardLanguage.tr);

  test('kurma, ilk parola, site kapatma, kilit ve yanlış parola gerçek kapıyla', () async {
    final e = await Engine.start();
    addTearDown(e.stop);
    final h = e.host();
    final c = GuardController(LineLink(h), own: true);
    addTearDown(c.dispose);
    await c.refresh();
    expect(c.status!.state, 'absent');
    expect((await h.state())!.installed, isNull);
    expect(await h.install(), GuardSetupResult.done);
    expect((await h.state())!.installed, '1.1.0');
    await c.refresh();
    expect(c.status!.ready, isTrue);
    expect(c.unlocked, isFalse);

    await LineLink(h).call('netguard.password', {'password': 'şifre1'}); // Türkçe harf bozulmadan gider
    await c.refresh();
    expect(c.unlocked, isTrue);
    expect(c.status!.manager, isTrue);
    expect(c.list, isNotNull);

    await c.edit(GuardEdit.site(const GuardSite('youtube.com', block: true)));
    expect(c.list!.sites.single.site, 'youtube.com');

    // İkinci pencere kilitli açılır.
    final other = LineLink(e.host());
    await expectLater(
      other.call('netguard.rules.get'),
      throwsA(isA<GuardException>().having((x) => x.reason, 'neden', 'proof_required')),
    );
    await expectLater(
      other.call('netguard.unlock', {'password': 'yanlış'}),
      throwsA(isA<GuardException>().having((x) => x.message, 'metin', 'Parola yanlış. Kalan deneme: 4')),
    );
    guardLanguage = GuardLanguage.en;
    await expectLater(
      other.call('netguard.unlock', {'password': 'yanlış'}),
      throwsA(isA<GuardException>().having((x) => x.message, 'metin', 'Wrong password. Attempts left: 3')),
    );
    expect((await other.call('netguard.unlock', {'password': 'şifre1'}))['unlocked'], isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('program yanında değilse kurulu değil der', () async {
    final h = WindowsHost(exe: '/yok/netguard.exe', settings: File('/yok/dil'));
    expect(await h.state(), isNull);
    expect((await LineLink(h).call('netguard.status'))['state'], 'absent');
    await expectLater(
      LineLink(h).call('netguard.rules.get'),
      throwsA(isA<GuardException>().having((x) => x.reason, 'neden', 'guard_stopped')),
    );
    expect(await h.readLanguage(), GuardLanguage.tr);
  });

  test('dil saklanır', () async {
    final d = await Directory.systemTemp.createTemp('netguard-dil');
    addTearDown(() => d.delete(recursive: true));
    final h = WindowsHost(exe: 'x', settings: File('${d.path}/a/dil'));
    await h.writeLanguage(GuardLanguage.en);
    expect(await h.readLanguage(), GuardLanguage.en);
  });

  Map<String, Object?> status({bool manager = false, bool has = false, bool open = false}) => {
    'result': {
      'state': 'ready',
      'unlocked': open,
      'auth': {'parentPassword': has, 'key': false, 'setPassword': true, 'audit': true},
      'status': {
        'engine': '1.1.0',
        'platform': 'android',
        'features': ['sites'],
        'hasManager': has,
        'role': manager ? 'manager' : null,
        'health': {'active': false, 'problem': 'vpn_permission'},
      },
    },
  };

  testWidgets('ilk açılışta parola ister; dil düğmesi bütün metinleri çevirir', (t) async {
    final h = Fixed({'netguard.status': status()});
    await t.pumpWidget(GuardApp(host: h, language: GuardLanguage.tr));
    await t.pumpAndSettle();
    expect(find.text('Ebeveyn parolası belirlenmemiş'), findsOneWidget);
    expect(find.text('Belirle'), findsOneWidget);
    expect(find.text('İzin ver'), findsOneWidget);
    expect(find.text('Yönetici seçilmemiş'), findsNothing);
    await t.tap(find.byIcon(Icons.language));
    await t.pumpAndSettle();
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    expect(h.written, GuardLanguage.en);
    final texts = [for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? ''];
    expect(texts, contains('No parent password set'));
    expect(texts.where((x) => x.contains(RegExp('[çğışöüÇĞİŞÖÜ]'))), isEmpty);
  });

  testWidgets('başka cihaz yönetiyorsa yalnız durum görünür', (t) async {
    await t.pumpWidget(GuardApp(host: Fixed({'netguard.status': status(has: true)}), language: GuardLanguage.tr));
    await t.pumpAndSettle();
    expect(find.textContaining('Kuralları başka bir cihaz yönetiyor'), findsOneWidget);
    expect(find.text('Aç'), findsNothing);
    expect(find.text('Ebeveyn parolasını değiştir'), findsNothing);
  });
}
