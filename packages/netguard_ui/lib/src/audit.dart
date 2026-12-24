import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'link.dart';
import 'model.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

/// Köprünün denetim günlüğü, en yenisi başta.
class AuditView extends StatefulWidget {
  const AuditView({super.key, required this.controller});
  final GuardController controller;

  @override
  State<AuditView> createState() => _AuditViewState();
}

class _AuditViewState extends State<AuditView> {
  late final Future<List<GuardAudit>> _entries = widget.controller.audit();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _entries,
    builder: (context, r) {
      final list = r.data;
      if (list == null) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: switch (r.error) {
              null => const CircularProgressIndicator(),
              GuardException(:final message) => Text(message),
              _ => Text(tx('Okunamadı', 'Couldn\'t be read')),
            },
          ),
        );
      }
      final now = DateTime.now();
      return Group(
        children: [
          if (list.isEmpty) GuardRow(title: tx('Kayıt yok', 'No entries')),
          for (final e in list)
            GuardRow(
              title: auditText(e),
              subtitle: [e.name, agoText(e.at, now), if (e.detail.isNotEmpty) e.detail].join(' · '),
            ),
        ],
      );
    },
  );
}
