import 'package:material_ui/material_ui.dart';

import 'link.dart';
import 'language.dart';

/// Eylemi yapar; olmazsa nedenini bildirimle gösterir.
Future<bool> guardTry(BuildContext context, Future<void> Function() f) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await f();
    return true;
  } on GuardException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

Color muted(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;

/// Başlıklı satır kutusu.
class Group extends StatelessWidget {
  const Group({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final t?)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Semantics(
              header: true,
              child: Text(t, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: muted(context))),
            ),
          ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, w) in children.indexed) ...[if (i > 0) const Divider(height: 1), w],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Satır: ad, açıklama ve sağda [end]. [onTap] varsa ok çıkar.
class GuardRow extends StatelessWidget {
  const GuardRow({super.key, this.icon, this.iconColor, required this.title, this.subtitle, this.end, this.onTap});
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? end;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, color: iconColor ?? Theme.of(context).colorScheme.primary),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: text.titleSmall),
                  if (subtitle case final s?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(s, style: text.bodySmall?.copyWith(color: muted(context))),
                    ),
                ],
              ),
            ),
            if (end != null) ...[const SizedBox(width: 12), end!],
            if (onTap != null && end == null) Icon(Icons.chevron_right, color: muted(context)),
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: onTap == null
          ? row
          : Semantics(
              button: true,
              child: InkWell(onTap: onTap, child: row),
            ),
    );
  }
}

/// Alt sayfa: başlık, varsa sabit cihaz çubuğu ve kaydırılan içerik.
Future<void> pushGuardPage(BuildContext context, String title, Widget child, {Widget? bar}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bar != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: bar),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      Align(
                        alignment: AlignmentDirectional.topStart,
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

/// Yazı kutusu denetleyicisini kendi ömrüyle yönetir.
class SecretDialog extends StatefulWidget {
  const SecretDialog({super.key, required this.title, required this.windows, required this.submit});
  final String title;

  /// true: Windows yöneticisi, false: ebeveyn parolası.
  final bool windows;
  final Future<void> Function(String password, String? account) submit;

  @override
  State<SecretDialog> createState() => _SecretDialogState();
}

class _SecretDialogState extends State<SecretDialog> {
  final _account = TextEditingController(), _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _ready => _password.text.isNotEmpty && (!widget.windows || _account.text.trim().isNotEmpty);

  Future<void> _submit() async {
    if (_busy || !_ready) return;
    setState(() => _busy = true);
    try {
      await widget.submit(_password.text, widget.windows ? _account.text.trim() : null);
      if (mounted) Navigator.of(context).pop(true);
    } on GuardException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
          _password.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.windows) ...[
          Text(
            tx(
              'Bu cihazda ebeveyn parolası yok; bir Windows yöneticisinin adını ve parolasını yazın.',
              'This device has no parent password; enter the name and password of a Windows administrator.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _account,
            autofocus: true,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: tx('Yönetici hesabı', 'Administrator account')),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _password,
          autofocus: !widget.windows,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: widget.windows ? tx('Parola', 'Password') : tx('Ebeveyn parolası', 'Parent password'),
            errorText: _error,
            errorMaxLines: 4,
          ),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: Text(tx('Vazgeç', 'Cancel'))),
      FilledButton(onPressed: _busy || !_ready ? null : _submit, child: Text(tx('Aç', 'Unlock'))),
    ],
  );
}

/// Yeni ebeveyn parolası; iki kez yazılır.
class NewPasswordDialog extends StatefulWidget {
  const NewPasswordDialog({super.key, required this.submit});
  final Future<void> Function(String password) submit;

  @override
  State<NewPasswordDialog> createState() => _NewPasswordDialogState();
}

class _NewPasswordDialogState extends State<NewPasswordDialog> {
  final _first = TextEditingController(), _second = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_first.text.length < 4)
      return setState(() => _error = tx('En az 4 karakter yazın', 'Enter at least 4 characters'));
    if (_first.text != _second.text)
      return setState(() => _error = tx('İki parola aynı değil', 'The passwords don\'t match'));
    setState(() => _busy = true);
    try {
      await widget.submit(_first.text);
      if (mounted) Navigator.of(context).pop();
    } on GuardException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tx('Ebeveyn parolası', 'Parent password')),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, field) in [_first, _second].indexed) ...[
          TextField(
            controller: field,
            autofocus: i == 0,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: i == 0
                  ? tx('Yeni parola', 'New password')
                  : tx('Yeni parola (yeniden)', 'New password (again)'),
              counterText: '',
              errorText: i == 1 ? _error : null,
              errorMaxLines: 4,
            ),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: i == 1 ? (_) => _submit() : null,
          ),
          const SizedBox(height: 12),
        ],
        Text(
          tx(
            'Unutursanız Güvenlik ağını kaldırıp yeniden kurmanız gerekir; kurallar silinir.',
            'If you forget it, you have to uninstall and reinstall Network Guard; the rules are deleted.',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: Text(tx('Vazgeç', 'Cancel'))),
      FilledButton(onPressed: _busy ? null : _submit, child: Text(tx('Kaydet', 'Save'))),
    ],
  );
}

/// Evet/hayır sorusu.
Future<bool> guardConfirm(BuildContext context, {required String title, String? body, required String yes}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: body == null ? null : Text(body),
        scrollable: true,
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tx('Vazgeç', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
        ],
      ),
    ) ??
    false;
