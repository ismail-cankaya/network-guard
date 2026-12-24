import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:netguard_ui/netguard_ui.dart';

/// Gerçek motor çekirdeği (`cmd/netguard-testengine`) ve önünde köprünün yaptığı kadarı: kimlik,
/// parola ("dogru") ve durum yanıtı.
class TestEngine {
  TestEngine._(this._p, this._dir, this.address);
  final Process _p;
  final Directory _dir;
  final (String, int) address;
  final paired = [
    {'id': 'tel-1', 'name': 'Telefon'},
    {'id': 'tel-2', 'name': 'Tablet'},
  ];

  static Future<TestEngine> start() async {
    final dir = await Directory.systemTemp.createTemp('netguard');
    final exe = Platform.environment['NETGUARD_TESTENGINE'];
    final args = ['--data', dir.path];
    final p = exe != null
        ? await Process.start(exe, args)
        : await Process.start('go', ['run', './cmd/netguard-testengine', ...args], workingDirectory: '../..');
    p.stderr.drain<void>().ignore();
    final line = await p.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final at = line.lastIndexOf(':');
    final e = TestEngine._(p, dir, (line.substring(0, at), int.parse(line.substring(at + 1))));
    final bridge = await e.link({'bridge': true});
    await bridge.raw('netguard.devices', {'paired': e.paired});
    await bridge.close();
    return e;
  }

  Future<EngineLink> link(Map<String, Object?> from) async =>
      EngineLink(await Socket.connect(address.$1, address.$2), from);
  Future<EngineLink> phone([String id = 'tel-1']) => link({'id': id, 'name': id});
  Future<EngineLink> local() => link({'local': true});

  Future<void> stop() async {
    await _p.stdin.close();
    await _p.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => _p.kill() ? 0 : 1);
    await _dir.delete(recursive: true);
  }
}

class EngineLink implements GuardLink {
  EngineLink(this._s, this._from) {
    _s.done.ignore(); // motor önce kapanabilir
    _s.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      final m = jsonDecode(l) as Map<String, Object?>;
      if (m['event'] != null) return _events.add(null);
      _waiting.remove(m['id'])?.complete(m);
    }, onError: (Object _) {});
  }
  final Socket _s;
  final Map<String, Object?> _from;
  final _events = StreamController<void>.broadcast();
  final _waiting = <int, Completer<Map<String, Object?>>>{};
  int _id = 0;
  bool _proof = false;

  /// Bağlantı kopuk gibi davranır.
  bool offline = false;

  @override
  Stream<void> get changes => _events.stream;

  Future<Map<String, Object?>> raw(String method, [Map<String, Object?>? params]) async {
    final id = ++_id;
    final done = _waiting[id] = Completer();
    _s.writeln(
      jsonEncode({
        'v': 1,
        'id': id,
        'method': method,
        'from': {..._from, 'proof': _proof},
        'params': params ?? {},
      }),
    );
    final m = await done.future.timeout(const Duration(seconds: 5));
    if (m['error'] case final Map e) {
      final reason = switch (e['code']) {
        'forbidden' => 'not_manager',
        final c => '$c',
      };
      throw GuardException(reason, '${e['message']}', seq: (e['data'] as Map?)?['seq'] as int?);
    }
    return (m['result']! as Map).cast<String, Object?>();
  }

  @override
  Future<Map<String, Object?>> call(String method, [Map<String, Object?>? params]) async {
    if (offline) throw const GuardException(GuardException.offline, 'Bağlantı yok');
    switch (method) {
      case 'netguard.unlock':
        if (params!['password'] != 'dogru') throw const GuardException('bad_password', 'Parola yanlış');
        _proof = true;
        return call('netguard.status');
      case 'netguard.lock':
        _proof = false;
        return {};
      case 'netguard.status':
        return {
          'state': 'ready',
          'unlocked': _proof,
          'auth': {'parentPassword': true, 'key': false},
          'status': await raw(method),
        };
    }
    // Adı köprü yazar.
    if (method == 'netguard.managers.set') {
      params = {...?params, 'name': params?['id'] == 'tel-1' ? 'Telefon' : 'Tablet'};
    }
    return raw(method, params);
  }

  Future<void> close() async {
    await _s.close();
    _s.destroy();
  }
}
