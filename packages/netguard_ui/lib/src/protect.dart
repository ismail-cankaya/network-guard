import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'model.dart';
import 'widgets.dart';

/// Kuralları aşmaya karşı önlemler.
class ProtectGroup extends StatelessWidget {
  const ProtectGroup({super.key, required this.controller, required this.onRun});
  final GuardController controller;
  final Future<void> Function(Future<void> Function()) onRun;

  @override
  Widget build(BuildContext context) {
    final p = controller.list!.protect;
    Widget choice(String title, String subtitle, bool value, GuardProtect Function(bool) next) => SwitchListTile(
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: (v) => onRun(() => controller.edit(GuardEdit.protect(next(v)))),
    );
    final windows = controller.status!.platform == 'windows';
    return Group(
      title: 'Aşma önlemleri',
      children: [
        if (windows)
          choice(
            'Tarayıcıların kendi DNS’ini kapat',
            'Chrome, Edge, Brave ve Firefox kuralları aşamaz; tarayıcıda “kuruluşunuz tarafından yönetiliyor” yazar',
            p.browsers,
            (v) => GuardProtect(browsers: v, vpn: p.vpn),
          ),
        choice(
          'VPN ve vekil sitelerini kapat',
          'Bilinen VPN sağlayıcıları ile siteleri başka adresten açan siteler',
          p.vpn,
          (v) => GuardProtect(browsers: p.browsers, vpn: v),
        ),
        GuardRow(
          icon: Icons.info_outline,
          title: 'Kurulu bir VPN programı kuralları aşar',
          subtitle: windows
              ? 'Dijital dengede o programı kısıtlayın ve kişiye yönetici olmayan bir hesap verin.'
              : 'Cihazda başka bir VPN açılırsa Güvenlik ağı durur ve size bildirilir.',
        ),
      ],
    );
  }
}
