import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'src/android_host.dart';
import 'src/app.dart';
import 'src/host.dart';
import 'src/windows_host.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final Host host = Platform.isWindows ? WindowsHost() : AndroidHost();
  runApp(GuardApp(host: host, language: await host.readLanguage()));
}
