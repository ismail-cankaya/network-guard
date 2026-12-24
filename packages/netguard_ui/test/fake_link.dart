import 'dart:async';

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
    this.health = const {'active': true},
    this.features = const ['sites', 'log'],
    Map<String, Object?>? list,
    this.log = const [],
  }) : list = list ?? {'seq': 1, 'mode': 'list', 'sites': <Object?>[]};

  String state;
  String? update;
  bool manager, hasManager, unlocked, parentPassword, key;
  Map<String, Object?> health;
  List<String> features;
  Map<String, Object?> list;
  List<Object?> log;
  GuardException? fail;
  final calls = <(String, Map<String, Object?>?)>[];
  final events = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => events.stream;

  Map<String, Object?> get _status => {
    'state': state,
    'update': ?update,
    'unlocked': unlocked,
    'auth': {'parentPassword': parentPassword, 'key': key},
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
      if (hasManager) {'id': 'tel-1', 'name': 'Telefon', 'role': 'manager'},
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
      case 'netguard.key':
        key = true;
        return _status;
      case 'netguard.rules.put':
        list = (params!['list']! as Map).cast();
        return {'list': list, 'applied': true, 'health': health};
      case 'netguard.rules.get':
        return {'list': list, 'applied': true, 'health': health};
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
