import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:netguard_ui/netguard_ui.dart';
import 'package:netguard_ui/src/domain.dart' show displaySite;
import 'package:netguard_ui/src/presets.dart';

void main() {
  test('adresler motorla aynı biçimde sadeleşir', () {
    final v = jsonDecode(File('../../contract/vectors/domains.json').readAsStringSync()) as Map;
    for (final c in v['cases'] as List) {
      expect(normalizeSite(c['in'] as String) ?? '', c['out'], reason: '${c['in']}');
    }
  });

  test('punycode okunur ada döner', () {
    for (final s in ['örnek.com', 'şarkı.com', 'çiçek.com.tr', 'münchen-ost.de', 'пример.рф', '例え.jp']) {
      expect(displaySite(normalizeSite(s)!), s);
    }
    expect(displaySite('xn--.com'), isNotEmpty);
    expect(displaySite('xn--9999999999.com'), isNotEmpty);
  });

  test('geniş uzantı uyarısı', () {
    expect(isWideSuffix('com.tr'), isTrue);
    expect(isWideSuffix('ornek.com.tr'), isFalse);
    expect(isWideSuffix('co.uk'), isTrue);
    expect(isWideSuffix('x.com'), isFalse);
  });

  test('hazır siteler sade, tek ve motorun sınırları içinde', () {
    final seen = <String>{};
    for (final p in guardPresets) {
      expect(p.withSites.length, lessThanOrEqualTo(50));
      for (final s in [p.site, ...p.withSites]) {
        expect(normalizeSite(s), s);
        expect(seen.add(s), isTrue, reason: s);
      }
    }
  });
}
