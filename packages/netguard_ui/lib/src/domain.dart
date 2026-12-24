import 'compose.dart';

/// Yazılan adresi sade alan adına çevirir ("https://www.örnek.com/a" → "xn--rnek-4qa.com");
/// site adı değilse null. Motorla aynı kural; ikisi de `contract/vectors/domains.json` ile sınanır.
String? normalizeSite(String text) {
  var s = text.trim();
  var i = s.indexOf('://');
  if (i >= 0) s = s.substring(i + 3);
  i = s.indexOf(RegExp('[/?#]'));
  if (i >= 0) s = s.substring(0, i);
  s = s.substring(s.lastIndexOf('@') + 1);
  i = s.indexOf(':');
  if (i >= 0) s = s.substring(0, i);
  if (s.startsWith('*.')) s = s.substring(2);
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  s = compose(s).replaceAll('İ', 'i').toLowerCase();
  s = s.split('.').map((l) => l.codeUnits.every((c) => c < 0x80) ? l : 'xn--${_punycode(l)}').join('.');
  while (s.startsWith('www.') && s.indexOf('.', 4) > 0) {
    s = s.substring(4); // bitene kadar: sonuç yeniden sadeleştirilince değişmemeli
  }
  final labels = s.split('.');
  if (s.length > 253 || labels.length < 2 || !labels.every(_label.hasMatch) || _digits.hasMatch(labels.last)) {
    return null;
  }
  return s;
}

final _label = RegExp(r'^(?!-)[a-z0-9_-]{1,63}(?<!-)$');
final _digits = RegExp(r'^\d+$');

/// Bütün bir uzantıyı kapatan ad ("com.tr"): kabul edilir, ama kullanıcı uyarılır.
bool isWideSuffix(String site) {
  final p = site.split('.');
  return p.length == 2 &&
      p[1].length == 2 &&
      const {
        'com',
        'co',
        'org',
        'net',
        'edu',
        'gov',
        'gen',
        'web',
        'biz',
        'info',
        'bel',
        'k12',
        'ac',
        'av',
        'dr',
        'name',
        'tv',
        'mil',
        'pol',
      }.contains(p[0]);
}

/// Ekranda okunan ad: punycode geri çevrilir.
String displaySite(String site) =>
    site.split('.').map((l) => l.startsWith('xn--') ? _unpunycode(l.substring(4)) ?? l : l).join('.');

// RFC 3492
const _base = 36, _tMin = 1, _tMax = 26;

int _adapt(int delta, int points, bool first) {
  delta = first ? delta ~/ 700 : delta ~/ 2;
  delta += delta ~/ points;
  var k = 0;
  while (delta > (_base - _tMin) * _tMax ~/ 2) {
    delta ~/= _base - _tMin;
    k += _base;
  }
  return k + (_base - _tMin + 1) * delta ~/ (delta + 38);
}

int _threshold(int k, int bias) => (k - bias).clamp(_tMin, _tMax);

String _digit(int d) => String.fromCharCode(d < 26 ? d + 97 : d - 26 + 48);

String _punycode(String label) {
  final runes = label.runes.toList();
  final basic = runes.where((r) => r < 0x80).toList();
  final out = StringBuffer(String.fromCharCodes(basic));
  if (basic.isNotEmpty) out.write('-');
  var n = 0x80, delta = 0, bias = 72, done = basic.length;
  while (done < runes.length) {
    final m = runes.where((r) => r >= n).reduce((a, b) => a < b ? a : b);
    delta += (m - n) * (done + 1);
    n = m;
    for (final r in runes) {
      if (r < n) delta++;
      if (r != n) continue;
      var q = delta;
      for (var k = _base; ; k += _base) {
        final t = _threshold(k, bias);
        if (q < t) break;
        out.write(_digit(t + (q - t) % (_base - t)));
        q = (q - t) ~/ (_base - t);
      }
      out.write(_digit(q));
      bias = _adapt(delta, done + 1, done == basic.length);
      delta = 0;
      done++;
    }
    delta++;
    n++;
  }
  return out.toString();
}

String? _unpunycode(String s) {
  final cut = s.lastIndexOf('-');
  final out = cut > 0 ? s.substring(0, cut).runes.toList() : <int>[];
  var n = 0x80, i = 0, bias = 72, at = cut > 0 ? cut + 1 : 0;
  while (at < s.length) {
    final old = i;
    var w = 1;
    for (var k = _base; ; k += _base) {
      if (at >= s.length) return null;
      final c = s.codeUnitAt(at++);
      final d = c >= 97 && c <= 122 ? c - 97 : (c >= 48 && c <= 57 ? c - 48 + 26 : -1);
      if (d < 0) return null;
      i += d * w;
      final t = _threshold(k, bias);
      if (d < t) break;
      w *= _base - t;
    }
    bias = _adapt(i - old, out.length + 1, old == 0);
    n += i ~/ (out.length + 1);
    i %= out.length + 1;
    if (n > 0x10FFFF) return null;
    out.insert(i++, n);
  }
  return String.fromCharCodes(out);
}
