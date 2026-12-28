import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

/// Ekran testlerinin cihazı: verilen durumu söyler, listeyi saklar.
class FakeLink implements GuardLink {
  FakeLink({
    this.state = 'ready',
    this.update,
    this.manager = true,
    this.hasManager = true,
    this.unlocked = true,
    this.parentPassword = true,
    this.key = false,
    this.ownPassword = false,
    this.health = const {'active': true},
    this.features = const ['sites', 'log'],
    Map<String, Object?>? list,
    this.log = const [],
    this.people = const [],
    this.profile,
  }) : list = list ?? {'seq': 1, 'mode': 'list', 'sites': <Object?>[]};

  String state;
  String? update;
  bool byApp = false;
  bool manager, hasManager, unlocked, parentPassword, key, ownPassword;
  Map<String, Object?> health;
  List<String> features;
  Map<String, Object?> list;
  List<Object?> log;
  List<Object?> people;
  String? profile;
  Map<String, Object?> checked = {'site': 'x.com', 'block': false, 'reason': '', 'rule': ''};
  GuardException? fail;
  final calls = <(String, Map<String, Object?>?)>[];
  final events = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => events.stream;

  Map<String, Object?> get _status => {
    'state': state,
    'update': ?update,
    'unlocked': unlocked,
    'auth': {
      'parentPassword': parentPassword,
      'key': key,
      if (ownPassword) ...{'setPassword': true, 'audit': true},
    },
    if (state != 'ready') 'manager': manager,
    if (state == 'ready')
      'status': {
        'engine': '0.3.0',
        'platform': 'windows',
        'features': features,
        'hasManager': hasManager,
        'health': health,
        if (manager) ...{'role': 'manager', 'seq': list['seq'], 'applied': health['active']},
      },
  };

  Map<String, Object?> get _devices => {
    'managers': [
      if (byApp)
        {'id': 'app', 'name': 'Uygulama', 'role': 'manager'}
      else if (hasManager)
        {'id': 'tel-1', 'name': 'Telefon', 'role': 'manager'},
    ],
    'paired': [
      {'id': 'tel-1', 'name': 'Telefon'},
      {'id': 'tel-2', 'name': 'Tablet'},
    ],
  };

  @override
  Future<Map<String, Object?>> call(String method, [Map<String, Object?>? params]) async {
    calls.add((method, params));
    if (fail case final e?) throw e;
    switch (method) {
      case 'netguard.status':
        return _status;
      case 'netguard.nonce':
        return {'nonce': 'n1'};
      case 'netguard.unlock':
        if (params!['password'] != 'dogru' && params['signature'] != 'imza') {
          throw const GuardException('bad_password', 'Parola yanlış. 4 deneme kaldı');
        }
        unlocked = true;
        return _status;
      case 'netguard.password':
        parentPassword = unlocked = true;
        return _status;
      case 'netguard.audit':
        return {
          'entries': [
            {'at': '2026-01-05T09:00:00Z', 'name': 'Bu telefon', 'action': 'netguard.unlock', 'result': 'denied'},
          ],
        };
      case 'netguard.key':
        key = true;
        return _status;
      case 'netguard.rules.put':
        list = (params!['list']! as Map).cast();
        return _rules;
      case 'netguard.rules.get':
        return _rules;
      case 'netguard.check':
        return checked;
      case 'netguard.log.get':
        return {'entries': log, 'keepHours': 24};
      case 'netguard.managers.get':
        return _devices;
      case 'netguard.managers.set':
        hasManager = true;
        manager = params!['id'] == 'tel-1' && manager;
        return _devices;
    }
    return {};
  }

  Map<String, Object?> get _rules => {'list': list, 'health': health, 'people': people, 'profile': ?profile};

  Map<String, Object?>? last(String method) => calls.lastWhere((c) => c.$1 == method).$2;
}

class FakeApprover implements GuardApprover {
  String? signature = 'imza';
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> has() async => true;
  @override
  Future<String> create() async => 'anahtar';
  @override
  Future<String?> sign(String nonce, {required String title, required String cancel}) async => signature;
}

const allFeatures = [
  'sites',
  'log',
  'allowlist',
  'schedules',
  'passes',
  'profiles',
  'person',
  'check',
  'protect',
  'backup',
];

class MemoryStore implements GuardStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String? value) async => value == null ? values.remove(key) : values[key] = value;
}

/// Telefonda başlığın sayfasını açar.
Future<void> openTab(WidgetTester t, String title) async {
  await t.ensureVisible(find.text(title).last);
  await t.tap(find.text(title).last);
  await t.pumpAndSettle();
}

/// Güvenlik ağının ilk sayfasına döner.
Future<void> backHome(WidgetTester t) async {
  t.state<NavigatorState>(find.byType(Navigator)).popUntil((r) => r.isFirst);
  await t.pumpAndSettle();
}
