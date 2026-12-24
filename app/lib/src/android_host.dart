import 'dart:async';

import 'package:flutter/services.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'host.dart';
import 'line_link.dart';

/// Motor aynı süreçte; satırlar `MainActivity`'ye gider.
class AndroidHost implements Host, LineTransport {
  AndroidHost() {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'changed') _changes.add(null);
    });
  }
  static const _ch = MethodChannel('netguard/app');
  final _changes = StreamController<void>.broadcast();

  @override
  LineTransport get transport => this;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<String> ask(String line) async {
    try {
      return (await _ch.invokeMethod<String>('ask', line))!;
    } on PlatformException {
      throw const EngineAway(installed: true); // parola kaydı bozuk: kapı açılmaz
    }
  }

  @override
  GuardInstaller? get installer => null;

  @override
  Future<void> Function()? get setup =>
      () => _ch.invokeMethod<void>('setup');

  @override
  Future<GuardLanguage> readLanguage() async =>
      GuardLanguage.values.asNameMap()[await _ch.invokeMethod<String>('language')] ?? GuardLanguage.tr;

  @override
  Future<void> writeLanguage(GuardLanguage l) => _ch.invokeMethod<void>('setLanguage', l.name);
}
