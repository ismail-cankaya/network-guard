import 'package:material_ui/material_ui.dart';

import 'frame.dart';
import 'model.dart';
import 'schedules.dart';
import 'sites.dart';
import 'texts.dart';
import 'widgets.dart';
import 'language.dart';

String profileName(GuardList list, String id) =>
    list.profiles.where((p) => p.id == id).firstOrNull?.name ?? tx('Profil', 'Profile');

/// Kişiye özel kurallar.
class ProfilesGroup extends StatelessWidget {
  const ProfilesGroup({super.key, required this.ui, required this.onEveryone});
  final GuardUi ui;

  /// Herkesin kurallarını açar.
  final VoidCallback onEveryone;

  @override
  Widget build(BuildContext context) {
    final controller = ui.c;
    final list = controller.list!;
    String person(GuardProfile p) =>
        controller.people.where((x) => x.id == p.link).firstOrNull?.name ??
        (p.link.isEmpty
            ? tx('Kişi seçilmedi; kullanılmıyor', 'No person chosen; not used')
            : tx('Kişi cihazda bulunamadı', 'Person not found on the device'));
    final people = Group(
      title: tx('Kuralı farklı olanlar', 'People with separate rules'),
      children: [
        for (final p in list.profiles)
          GuardRow(
            icon: Icons.person_outline,
            title: p.name,
            subtitle: [
              person(p),
              if (p.mode case final m?) modeTitles[m]!,
              if (controller.profile == p.id) tx('şu an kullanıyor', 'using it now'),
            ].join(' · '),
            onTap: () => _open(context, p),
          ),
        GuardRow(
          icon: Icons.person_add_alt,
          title: tx('Kişi ekle', 'Add person'),
          subtitle: tx('Bir kişi için ayrı kip ve siteler', 'Separate mode and sites for one person'),
          onTap: () => _open(context, null),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        people,
        Group(
          children: [
            GuardRow(
              icon: Icons.group_outlined,
              title: tx('Geri kalan herkes', 'Everyone else'),
              subtitle: modeTitles[list.mode],
              onTap: onEveryone,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _open(BuildContext context, GuardProfile? p) => ui.page(
    context,
    p == null ? tx('Kişi ekle', 'Add person') : p.name,
    ProfileEditor(
      list: ui.c.list!,
      people: ui.c.people,
      profile: p,
      onSave: (v) => ui.edit([GuardEdit.profile(v)]),
      onRemove: p == null ? null : () => ui.edit(removeProfile(ui.c.list!, p.id)),
    ),
  );
}

/// Profil silinince yalnız ona ait saatler ve süreli izinler de silinir.
List<GuardEdit> removeProfile(GuardList list, String id) => [
  for (final s in list.schedules)
    if (s.profile == id) GuardEdit.item('schedules', s.id, null),
  for (final p in list.passes(DateTime.fromMillisecondsSinceEpoch(0)))
    if (p.profile == id) GuardEdit.item('passes', p.id, null),
  GuardEdit.item('profiles', id, null),
];

class ProfileEditor extends StatefulWidget {
  const ProfileEditor({
    super.key,
    required this.list,
    required this.people,
    required this.profile,
    required this.onSave,
    this.onRemove,
  });
  final GuardList list;
  final List<GuardPerson> people;
  final GuardProfile? profile;
  final Future<void> Function(GuardProfile p) onSave;
  final Future<void> Function()? onRemove;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  late final _name = TextEditingController(text: widget.profile?.name);
  late String _link = widget.profile?.link ?? '';
  late GuardMode? _mode = widget.profile?.mode;
  late List<GuardSite> _sites = widget.profile?.sites ?? const [];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Başka profilde olan kişi seçilemez.
  bool _free(GuardPerson p) => !widget.list.profiles.any((x) => x.link == p.id && x.id != widget.profile?.id);

  void _template(String name, GuardMode mode) => setState(() {
    if (_name.text.trim().isEmpty) _name.text = name;
    _mode = mode;
  });

  Future<void> _remove() async {
    if (!await guardConfirm(
          context,
          title: tx('${widget.profile!.name} silinsin mi?', 'Delete ${widget.profile!.name}?'),
          body: tx(
            'Bu profilin saatleri ve süreli izinleri de silinir. Kişiye herkesin kuralları uygulanır.',
            'This profile\'s hours and timed passes are deleted too. Everyone\'s rules apply to the person.',
          ),
          yes: tx('Sil', 'Delete'),
        ) ||
        !mounted) {
      return;
    }
    Navigator.of(context).pop();
    await widget.onRemove!();
  }

  @override
  Widget build(BuildContext context) {
    Widget sites(bool block) => SitesGroup(
      block: block,
      sites: _sites,
      onAdd: (added) async => setState(() => _sites = [..._sites, ...added]),
      onRemove: (s) async => setState(() => _sites = [..._sites.where((x) => x.site != s.site)]),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.profile == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: Text(tx('Çocuk', 'Child')),
                  onPressed: () => _template(tx('Çocuk', 'Child'), GuardMode.allowlist),
                ),
                ActionChip(
                  label: Text(tx('Yetişkin', 'Adult')),
                  onPressed: () => _template(tx('Yetişkin', 'Adult'), GuardMode.free),
                ),
              ],
            ),
          ),
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: InputDecoration(labelText: tx('Profilin adı', 'Profile name')),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Group(
          title: tx('Kişi', 'Person'),
          children: [
            if (widget.people.isEmpty)
              GuardRow(
                title: tx('Cihazdaki kişiler bilinmiyor', 'The people on the device aren\'t known'),
                subtitle: tx(
                  'Uzaktan Kontrol hizmeti çalışınca gelir.',
                  'They appear when the Remote Control service runs.',
                ),
              ),
            RadioGroup<String>(
              groupValue: _link,
              onChanged: (v) => setState(() => _link = v!),
              child: Column(
                children: [
                  for (final p in widget.people)
                    RadioListTile<String>(
                      value: p.id,
                      enabled: _free(p),
                      title: Text(p.name),
                      subtitle: Text(
                        !_free(p)
                            ? tx('Başka bir profilde', 'In another profile')
                            : (p.kid ? tx('Çocuk profili', 'Child profile') : tx('Hesap', 'Account')),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        Group(
          title: tx('Kip', 'Mode'),
          children: [
            RadioGroup<GuardMode?>(
              groupValue: _mode,
              onChanged: (v) => setState(() => _mode = v),
              child: Column(
                children: [
                  RadioListTile<GuardMode?>(value: null, title: Text(tx('Cihazınki', 'Same as the device'))),
                  for (final m in GuardMode.values) RadioListTile<GuardMode?>(value: m, title: Text(modeTitles[m]!)),
                ],
              ),
            ),
          ],
        ),
        sites(false),
        sites(true),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            tx(
              'Bu kişinin siteleri, herkesin sitelerinden önce gelir. Cihaz “Serbest” ise profil de uygulanmaz.',
              'This person\'s sites come before everyone\'s sites. If the device is “Free”, the profile isn\'t applied either.',
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted(context)),
          ),
        ),
        EditorButtons(
          onRemove: widget.onRemove == null ? null : _remove,
          onSave: _name.text.trim().isEmpty
              ? null
              : () {
                  Navigator.of(context).pop();
                  widget.onSave(
                    GuardProfile(
                      id: widget.profile?.id ?? newGuardId(),
                      name: _name.text.trim(),
                      link: _link,
                      mode: _mode,
                      sites: _sites,
                    ),
                  );
                },
        ),
      ],
    );
  }
}
