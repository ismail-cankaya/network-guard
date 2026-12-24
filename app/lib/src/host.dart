import 'package:netguard_ui/netguard_ui.dart';

import 'line_link.dart';

/// Uygulamanın çalıştığı cihaz.
abstract interface class Host {
  /// Motora giden satırlar.
  LineTransport get transport;

  /// Windows'ta motoru kurar; Android'de motor bu APK'nın içindedir.
  GuardInstaller? get installer;

  /// VPN iznini isteyen ekran; yoksa null.
  Future<void> Function()? get setup;

  Future<GuardLanguage> readLanguage();
  Future<void> writeLanguage(GuardLanguage l);
}
