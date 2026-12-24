import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'model.dart';
import 'widgets.dart';
import 'language.dart';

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
      title: tx('Aşma önlemleri', 'Bypass protection'),
      children: [
        if (windows)
          choice(
            tx('Tarayıcıların kendi DNS’ini kapat', 'Turn off the browsers\' own DNS'),
            tx(
              'Chrome, Edge, Brave ve Firefox kuralları aşamaz; tarayıcıda “kuruluşunuz tarafından yönetiliyor” yazar',
              'Chrome, Edge, Brave and Firefox can\'t get around the rules; the browser says “managed by your organization”',
            ),
            p.browsers,
            (v) => GuardProtect(browsers: v, vpn: p.vpn),
          ),
        choice(
          tx('VPN ve vekil sitelerini kapat', 'Block VPN and proxy sites'),
          tx(
            'Bilinen VPN sağlayıcıları ile siteleri başka adresten açan siteler',
            'Known VPN providers and sites that open other sites through their own address',
          ),
          p.vpn,
          (v) => GuardProtect(browsers: p.browsers, vpn: v),
        ),
        GuardRow(
          icon: Icons.info_outline,
          title: tx('Kurulu bir VPN programı kuralları aşar', 'An installed VPN program gets around the rules'),
          subtitle: windows
              ? tx(
                  'Dijital dengede o programı kısıtlayın ve kişiye yönetici olmayan bir hesap verin.',
                  'Restrict that program in Digital balance and give the person an account that isn\'t an administrator.',
                )
              : tx(
                  'Cihazda başka bir VPN açılırsa Güvenlik ağı durur ve size bildirilir.',
                  'If another VPN is turned on on the device, Network Guard stops and you are notified.',
                ),
        ),
      ],
    );
  }
}
