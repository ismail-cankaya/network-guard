import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:netguard_ui/netguard_ui.dart';

import 'host.dart';
import 'line_link.dart';

class GuardApp extends StatefulWidget {
  const GuardApp({super.key, required this.host, required this.language});
  final Host host;
  final GuardLanguage language;

  @override
  State<GuardApp> createState() => _GuardAppState();
}

class _GuardAppState extends State<GuardApp> {
  late final _c = GuardController(LineLink(widget.host.transport), own: true);

  @override
  void initState() {
    super.initState();
    guardLanguage = widget.language;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _language(GuardLanguage l) {
    setState(() => guardLanguage = l);
    unawaited(widget.host.writeLanguage(l));
  }

  ThemeData _theme(Brightness b) => ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3F51B5), brightness: b),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: tx('Güvenlik ağı', 'Network Guard'),
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    locale: Locale(guardLanguage.name),
    supportedLocales: const [Locale('tr'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      appBar: AppBar(
        title: Text(tx('Güvenlik ağı', 'Network Guard')),
        actions: [
          PopupMenuButton<GuardLanguage>(
            icon: const Icon(Icons.language),
            tooltip: tx('Dil', 'Language'),
            initialValue: guardLanguage,
            onSelected: _language,
            itemBuilder: (_) => const [
              PopupMenuItem(value: GuardLanguage.tr, child: Text('Türkçe')),
              PopupMenuItem(value: GuardLanguage.en, child: Text('English')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                // Dil değişince bütün sayfa yeniden kurulur.
                child: GuardView(
                  key: ValueKey(guardLanguage),
                  controller: _c,
                  installer: widget.host.installer,
                  onSetup: widget.host.setup,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
