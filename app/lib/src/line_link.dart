import 'dart:convert';

import 'package:netguard_ui/netguard_ui.dart';

/// Motora tek satırlık istek zarfı taşır.
abstract interface class LineTransport {
  /// Yanıt satırı; motora ulaşılamazsa [EngineAway].
  Future<String> ask(String line);

  /// Motorda bir şey değişti ya da bağlantı kurulup koptu.
  Stream<void> get changes;
}

/// Motor kurulu değil ([installed] false) ya da çalışmıyor.
class EngineAway implements Exception {
  const EngineAway({required this.installed});
  final bool installed;
}

/// Uygulamanın kapısı (ADR-0023). Metinleri dile göre burada seçilir; motorunki gösterilmez.
class LineLink implements GuardLink {
  LineLink(this._t);
  final LineTransport _t;
  int _id = 0;

  @override
  Stream<void> get changes => _t.changes;

  @override
  Future<Map<String, Object?>> call(String method, [Map<String, Object?>? params]) async {
    final String line;
    try {
      line = await _t.ask(jsonEncode({'v': 1, 'id': ++_id, 'method': method, 'params': params ?? const {}}));
    } on EngineAway catch (e) {
      if (method == 'netguard.status') return {'state': e.installed ? 'stopped' : 'absent'};
      throw GuardException('guard_stopped', tx('Güvenlik ağı çalışmıyor.', 'Network Guard isn\'t running.'));
    }
    final m = jsonDecode(line) as Map<String, Object?>;
    if (m['error'] case final Map e) throw _error('${e['code']}', e['data'] as Map? ?? const {});
    return (m['result'] as Map? ?? const {}).cast<String, Object?>();
  }

  static GuardException _error(String code, Map data) {
    switch (code) {
      case 'bad_password':
        final n = data['remainingAttempts'];
        return GuardException(code, tx('Parola yanlış. Kalan deneme: $n', 'Wrong password. Attempts left: $n'));
      case 'locked_out':
        final m = ((data['retryAfter'] as num? ?? 60) / 60).ceil();
        return GuardException(
          code,
          tx(
            'Çok fazla yanlış deneme. $m dakika sonra yeniden deneyin.',
            'Too many wrong attempts. Try again in $m min.',
          ),
        );
      case 'no_password':
        return GuardException(code, tx('Önce parola belirleyin.', 'Set a password first.'));
      case 'forbidden':
        return GuardException('not_manager', tx('Bu işlem yöneticinindir.', 'Only the manager can do this.'));
      case 'proof_required':
        return GuardException(code, tx('Parola gerekiyor.', 'A password is needed.'));
      case 'stale':
        return GuardException(
          code,
          tx('Kurallar bu sırada değişti; yeniden deneyin.', 'The rules changed meanwhile; try again.'),
          seq: data['seq'] as int?,
        );
      case 'update_required':
        return GuardException(
          code,
          tx(
            'Uygulama ile motorun sürümü uyuşmuyor; ikisini güncelleyin.',
            'App and engine versions don\'t match; update both.',
          ),
        );
      case 'invalid':
        return GuardException(code, tx('Bu değer kabul edilmedi.', 'This value wasn\'t accepted.'));
      default:
        return GuardException(code, tx('Yapılamadı. Yeniden deneyin.', 'Couldn\'t be done. Try again.'));
    }
  }
}
