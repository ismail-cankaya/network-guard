import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// Motorun bu cihazdaki kurulumu.
class GuardSetup {
  const GuardSetup({required this.wanted, this.installed, this.running = false, this.percent, this.windows = false});

  /// Uygulamanın kuracağı sürüm.
  final String wanted;

  /// Kurulu sürüm; null: kurulu değil.
  final String? installed;

  /// İndirme ya da kurma sürüyor.
  final bool running;

  /// İndirme yüzdesi; inmiyorsa null.
  final int? percent;
  final bool windows;

  /// Kurulu sürüm eski. Daha yenisi olduğu gibi kalır.
  bool get outdated => installed != null && _older(installed!, wanted);

  static bool _older(String have, String want) {
    List<int> parts(String v) => [for (final p in v.split('.')) int.tryParse(p) ?? -1];
    final h = parts(have), w = parts(want);
    for (final (i, b) in w.indexed) {
      final a = i < h.length ? h[i] : 0;
      if (a != b) return a < b;
    }
    return false;
  }
}

/// `waiting`: Android'in onay penceresi açıldı; sonucu durumdan anlaşılır.
enum GuardSetupResult { done, waiting, cancelled, permission, offline, missing, untrusted, busy, failed }

/// Motoru indiren, doğrulayan ve kuran taraf; uygulama sağlar (ADR-0022).
abstract interface class GuardInstaller {
  /// null: bu cihazda uygulamadan kurulamaz.
  Future<GuardSetup?> state();

  /// Bitene ya da Android'in onayı açılana kadar bekler.
  Future<GuardSetupResult> install();
}

/// Kurma ve güncelleme kutusu; kurulu ve güncelse boş.
class SetupCard extends StatefulWidget {
  const SetupCard({super.key, required this.installer, required this.onDone});
  final GuardInstaller installer;
  final Future<void> Function() onDone;

  static const poll = Duration(seconds: 1);

  @override
  State<SetupCard> createState() => _SetupCardState();
}

class _SetupCardState extends State<SetupCard> with WidgetsBindingObserver {
  GuardSetup? _s;
  GuardSetupResult? _result;
  bool _installing = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// Android'in izin ya da kurma ekranından dönünce.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    _timer?.cancel();
    final before = _s?.installed;
    final s = await widget.installer.state();
    if (!mounted) return;
    setState(() => _s = s);
    if (before != null && s?.installed != before || before == null && s?.installed != null) {
      unawaited(widget.onDone());
    }
    if (_installing || (s?.running ?? false)) {
      _timer?.cancel();
      _timer = Timer(SetupCard.poll, _refresh);
    }
  }

  Future<void> _install() async {
    final s = _s!;
    final update = s.installed != null;
    if (!await guardConfirm(
      context,
      title: update ? 'Güvenlik ağı güncellensin mi?' : 'Güvenlik ağı kurulsun mu?',
      body: [
        'Sürüm ${s.wanted} GitHub\'dan indirilir, doğrulanır ve kurulur.',
        if (s.windows)
          'Windows yönetici onayı sorar.'
        else
          'Android önce bu uygulamaya yükleme izni, sonra kurma onayı sorabilir.',
        if (!update && s.windows)
          'İlk kez kurmadan önce bir geri yükleme noktası oluşturun: Başlat\'a "Geri yükleme noktası oluştur" yazın.',
        update ? 'Kurallar kalır.' : 'Kurmak hiçbir siteyi kapatmaz; kuralları seçtiğiniz yönetici gönderir.',
      ].join('\n\n'),
      yes: update ? 'Güncelle' : 'Kur',
    )) {
      return;
    }
    if (!mounted || _installing) return;
    setState(() {
      _installing = true;
      _result = null;
    });
    unawaited(_refresh());
    final r = await widget.installer.install();
    if (!mounted) return;
    setState(() {
      _installing = false;
      _result = r;
    });
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox.shrink();
    final busy = _installing || s.running;
    if (!busy && s.installed != null && !s.outdated) return const SizedBox.shrink();
    final problem = _problem(_result);
    return Group(
      children: [
        if (busy) ...[
          Semantics(
            liveRegion: true,
            child: GuardRow(
              icon: Icons.download_outlined,
              title: 'Güvenlik ağı',
              subtitle: s.percent != null ? 'İndiriliyor: %${s.percent}' : 'Kuruluyor…',
            ),
          ),
          LinearProgressIndicator(value: s.percent == null ? null : s.percent! / 100),
        ] else
          GuardRow(
            icon: s.installed == null ? Icons.shield_outlined : Icons.system_update_alt,
            title: s.installed == null ? 'Güvenlik ağı bu cihazda kurulu değil' : 'Yeni sürüm var: ${s.wanted}',
            subtitle:
                problem ??
                (s.installed == null
                    ? 'Seçilen siteleri bu cihazda kapatır. Yalnız denetlenecek cihaza kurun.'
                    : 'Kurulu sürüm ${s.installed}. Güncellerken kurallar kalır.'),
            end: TextButton(
              onPressed: _install,
              child: Text(problem != null ? 'Yeniden dene' : (s.installed == null ? 'Kur' : 'Güncelle')),
            ),
          ),
      ],
    );
  }

  static String? _problem(GuardSetupResult? r) => switch (r) {
    null || GuardSetupResult.done => null,
    GuardSetupResult.waiting => 'Android\'in penceresinde onaylayın.',
    GuardSetupResult.cancelled => 'Onay verilmedi; bir şey değişmedi.',
    GuardSetupResult.permission => 'Açılan ayarda bu uygulamaya yükleme izni verin, sonra yeniden deneyin.',
    GuardSetupResult.offline => 'İndirilemedi. İnternet bağlantısını denetleyin.',
    GuardSetupResult.missing => 'Bu sürüm indirme sayfasında bulunamadı.',
    GuardSetupResult.untrusted => 'İnen dosya beklenen dosya değil; kurulmadı.',
    GuardSetupResult.busy => 'Başka bir kurulum sürüyor.',
    GuardSetupResult.failed => 'Kurulamadı.',
  };
}
