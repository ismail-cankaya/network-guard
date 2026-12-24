import 'dart:async';

import 'controller.dart';

/// Bir cihazdaki motora giden yol. Uygulama kendi şifreli bağlantısıyla sağlar.
abstract interface class GuardLink {
  /// `netguard.*` isteği; yapılamazsa [GuardException].
  Future<Map<String, Object?>> call(String method, [Map<String, Object?>? params]);

  /// Cihazda durum, liste ya da yönetici değişti.
  Stream<void> get changes;
}

/// Telefonun parmak izi ya da ekran kilidiyle onayı; yoksa her açılışta parola sorulur.
abstract interface class GuardApprover {
  /// Bu telefonda parmak izi ya da ekran kilidi var.
  Future<bool> available();

  /// Bu cihaz için anahtar var.
  Future<bool> has();

  /// Yeni anahtarın açık yarısı.
  Future<String> create();

  /// [nonce] için imza; null: vazgeçildi. Anahtar geçersizse [GuardException].
  Future<String?> sign(String nonce, {required String title, required String cancel});
}

/// Telefonda küçük metinler saklar: gönderilmeyi bekleyen değişiklikler ve ortak cihazlar.
abstract interface class GuardStore {
  Future<String?> read(String key);

  /// null: sil.
  Future<void> write(String key, String? value);
}

/// Bu telefonun eşli olduğu öteki cihazlar.
abstract interface class GuardPeers {
  List<({String id, String name})> get others;

  /// Yeni denetleyici; kapatmak isteyenin işidir.
  GuardController open(String id);
}

/// İsteğin neden yapılamadığı. [message] kullanıcıya gösterilebilir.
class GuardException implements Exception {
  const GuardException(this.reason, this.message, {this.seq});

  /// Köprünün nedeni (`proof_required`, `not_manager`, `stale`, `update_required`,
  /// `guard_stopped`, `bad_signature`, …); bağlantı yoksa [offline].
  final String reason;
  final String message;

  /// `stale`: cihazdaki listenin sırası.
  final int? seq;

  static const offline = 'offline';

  /// Cihaza ya da motora ulaşılamadı: değişiklik sonra yeniden gönderilebilir.
  bool get later => reason == offline || reason == 'guard_stopped' || reason == 'proof_required';

  @override
  String toString() => 'GuardException($reason): $message';
}
