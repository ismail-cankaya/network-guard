import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'widgets.dart';
import 'language.dart';

/// Motorun bu cihazdaki kurulumu.
class GuardSetup {
  const GuardSetup({
    required this.wanted,
    this.installed,
    this.running = false,
    this.percent,
    this.windows = false,
    this.bundled = false,
  });

  /// Uygulamanın kuracağı sürüm.
  final String wanted;

  /// Kurulu sürüm; null: kurulu değil.
  final String? installed;

  /// İndirme ya da kurma sürüyor.
  final bool running;

  /// İndirme yüzdesi; inmiyorsa null.
  final int? percent;
  final bool windows;

  /// Program uygulamanın yanında: indirilmez, uygulama zaten yönetici olarak açık.
  final bool bundled;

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
      title: update
          ? tx('Güvenlik ağı güncellensin mi?', 'Update Network Guard?')
          : tx('Güvenlik ağı kurulsun mu?', 'Install Network Guard?'),
      body: [
        if (s.bundled)
          tx('Sürüm ${s.wanted} kurulur.', 'Version ${s.wanted} is installed.')
        else
          tx(
            'Sürüm ${s.wanted} GitHub\'dan indirilir, doğrulanır ve kurulur.',
            'Version ${s.wanted} is downloaded from GitHub, verified and installed.',
          ),
        if (s.bundled)
          ''
        else if (s.windows)
          tx('Windows yönetici onayı sorar.', 'Windows asks for administrator approval.')
        else
          tx(
            'Android önce bu uygulamaya yükleme izni, sonra kurma onayı sorabilir.',
            'Android may first ask you to let this app install apps, then to confirm the installation.',
          ),
        if (!update && s.windows)
          tx(
            'İlk kez kurmadan önce bir geri yükleme noktası oluşturun: Başlat\'a "Geri yükleme noktası oluştur" yazın.',
            'Before the first installation, create a restore point: type "Create a restore point" in Start.',
          ),
        update
            ? tx('Kurallar kalır.', 'The rules stay.')
            : tx(
                s.bundled
                    ? 'Kurmak hiçbir siteyi kapatmaz.'
                    : 'Kurmak hiçbir siteyi kapatmaz; kuralları seçtiğiniz yönetici gönderir.',
                s.bundled
                    ? 'Installing doesn\'t block any site.'
                    : 'Installing doesn\'t block any site; the manager you choose sends the rules.',
              ),
      ].where((x) => x.isNotEmpty).join('\n\n'),
      yes: update ? tx('Güncelle', 'Update') : tx('Kur', 'Install'),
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
              title: tx('Güvenlik ağı', 'Network Guard'),
              subtitle: s.percent != null
                  ? tx('İndiriliyor: %${s.percent}', 'Downloading: ${s.percent}%')
                  : tx('Kuruluyor…', 'Installing…'),
            ),
          ),
          LinearProgressIndicator(value: s.percent == null ? null : s.percent! / 100),
        ] else
          GuardRow(
            icon: s.installed == null ? Icons.shield_outlined : Icons.system_update_alt,
            title: s.installed == null
                ? tx('Güvenlik ağı bu cihazda kurulu değil', 'Network Guard isn\'t installed on this device')
                : tx('Yeni sürüm var: ${s.wanted}', 'New version available: ${s.wanted}'),
            subtitle:
                problem ??
                (s.installed == null
                    ? tx(
                        'Seçilen siteleri bu cihazda kapatır. Yalnız denetlenecek cihaza kurun.',
                        'Blocks selected sites on this device. Install it only on the device to be supervised.',
                      )
                    : tx(
                        'Kurulu sürüm ${s.installed}. Güncellerken kurallar kalır.',
                        'Installed version ${s.installed}. The rules stay when you update.',
                      )),
            end: TextButton(
              onPressed: _install,
              child: Text(
                problem != null
                    ? tx('Yeniden dene', 'Try again')
                    : (s.installed == null ? tx('Kur', 'Install') : tx('Güncelle', 'Update')),
              ),
            ),
          ),
      ],
    );
  }

  static String? _problem(GuardSetupResult? r) => switch (r) {
    null || GuardSetupResult.done => null,
    GuardSetupResult.waiting => tx('Android\'in penceresinde onaylayın.', 'Confirm in the Android window.'),
    GuardSetupResult.cancelled => tx('Onay verilmedi; bir şey değişmedi.', 'Not approved; nothing changed.'),
    GuardSetupResult.permission => tx(
      'Açılan ayarda bu uygulamaya yükleme izni verin, sonra yeniden deneyin.',
      'Allow this app to install apps in the settings that opened, then try again.',
    ),
    GuardSetupResult.offline => tx(
      'İndirilemedi. İnternet bağlantısını denetleyin.',
      'Couldn\'t download. Check the internet connection.',
    ),
    GuardSetupResult.missing => tx(
      'Bu sürüm indirme sayfasında bulunamadı.',
      'This version wasn\'t found on the download page.',
    ),
    GuardSetupResult.untrusted => tx(
      'İnen dosya beklenen dosya değil; kurulmadı.',
      'The downloaded file isn\'t the expected one; it wasn\'t installed.',
    ),
    GuardSetupResult.busy => tx('Başka bir kurulum sürüyor.', 'Another installation is in progress.'),
    GuardSetupResult.failed => tx('Kurulamadı.', 'Couldn\'t install.'),
  };
}
