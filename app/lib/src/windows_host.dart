import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:netguard_ui/netguard_ui.dart';

import 'host.dart';
import 'line_link.dart';

/// Motor ayrı bir hizmettir. Yandaki `netguard.exe` onu kurar ve satırları ona taşır (ADR-0024).
class WindowsHost implements Host, LineTransport, GuardInstaller {
  WindowsHost({String? exe, this.relay = const ['app'], File? settings})
    : _exe = exe ?? '${File(Platform.resolvedExecutable).parent.path}\\netguard.exe',
      _settings = settings ?? File('${Platform.environment['LOCALAPPDATA']}\\NetworkGuardApp\\language');
  final String _exe;
  final List<String> relay;
  final File _settings;

  final _changes = StreamController<void>.broadcast();
  Process? _p;
  Future<Process>? _starting;
  final _waiting = <Completer<String>>[];
  bool _installing = false;

  @override
  LineTransport get transport => this;

  @override
  Stream<void> get changes => _changes.stream;

  Future<Process> _process() async {
    if (_p case final p?) return p;
    final p = await (_starting ??= Process.start(_exe, relay));
    _starting = null;
    if (_p == p) return p;
    _p = p;
    p.stderr.drain<void>().ignore();
    p.stdin.done.ignore();
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_line, onDone: () => _gone(p));
    return p;
  }

  /// Motor istekleri sırayla yanıtlar.
  void _line(String l) {
    if ((jsonDecode(l) as Map)['event'] != null) return _changes.add(null);
    if (_waiting.isNotEmpty) _waiting.removeAt(0).complete(l);
  }

  void _gone(Process p) {
    if (_p != p) return;
    _p = null;
    final open = [..._waiting];
    _waiting.clear();
    for (final c in open) {
      c.completeError(const EngineAway(installed: true));
    }
    if (open.isEmpty) _changes.add(null); // hizmet durdu ya da güncellendi
  }

  @override
  Future<String> ask(String line) async {
    try {
      final p = await _process();
      final done = Completer<String>();
      _waiting.add(done);
      p.stdin.add(utf8.encode('$line\n'));
      return await done.future;
    } on ProcessException {
      _starting = null;
      throw const EngineAway(installed: false);
    } on EngineAway {
      throw EngineAway(installed: (await state())?.installed != null);
    }
  }

  @override
  GuardInstaller get installer => this;

  @override
  Future<void> Function()? get setup => null;

  @override
  Future<GuardSetup?> state() async {
    final Map<String, Object?> m;
    try {
      final r = await Process.run(_exe, const ['state'], stdoutEncoding: utf8);
      m = jsonDecode(r.stdout as String) as Map<String, Object?>;
    } on Exception {
      return null; // netguard.exe yanında değil
    }
    final version = m['version'] as String;
    return GuardSetup(
      wanted: m['wanted']! as String,
      installed: m['installed'] == true ? (version.isEmpty ? '0' : version) : null,
      running: _installing,
      windows: true,
      bundled: true,
    );
  }

  @override
  Future<GuardSetupResult> install() async {
    if (_installing) return GuardSetupResult.busy;
    _installing = true;
    try {
      final r = await Process.run(_exe, const ['install']);
      return r.exitCode == 0 ? GuardSetupResult.done : GuardSetupResult.failed;
    } on ProcessException {
      return GuardSetupResult.failed;
    } finally {
      _installing = false;
    }
  }

  @override
  Future<GuardLanguage> readLanguage() async {
    try {
      return GuardLanguage.values.asNameMap()[(await _settings.readAsString()).trim()] ?? GuardLanguage.tr;
    } on FileSystemException {
      return GuardLanguage.tr;
    }
  }

  @override
  Future<void> writeLanguage(GuardLanguage l) async {
    await _settings.parent.create(recursive: true);
    await _settings.writeAsString(l.name);
  }
}
