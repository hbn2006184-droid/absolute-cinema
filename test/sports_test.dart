import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/sports.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const names = {
    'bein:1': [
      'beIN Sports 1', 'BEIN SPORT 1 HD', 'AR: beIN SPORTS 1 FHD', 'AR| BEIN SPORTS 1 4K', '|AR| BeIN Sports HD1', 'beIN SPORTS HD 1',
      'beinsports1', 'BEIN 1', 'bein sport1 hevc', 'beIN Sports 1 ᶠᴴᴰ', 'beIN SPORTS ¹ HD', 'be IN Sports 1', 'VIP | beIN SPORTS 1 | 1080p 50fps',
      'beIN Sports 1 (Backup)', 'QA: beIN SPORTS 1 RAW', 'بي ان سبورت 1', 'بي إن سبورتس ١ HD', 'بين سبورت 1', 'beIN Sport 1 Arabic', 'MENA beIN SPORTS PREMIUM 1 H265',
      '[AR] beIN-Sports-1 UHD', 'beIN.Sports.1.HD',
    ],
    'bein:7': ['beIN SPORTS 7 HD', 'AR-BEIN SPORTS 7 SD'],
    'bein:max1': ['beIN SPORTS MAX 1', 'AR: beIN MAX 1 FHD', 'BEIN SPORTS MAX1 HD', 'بي ان سبورت ماكس 1', 'beIN 4K MAX 1'],
    'bein:xtra2': ['beIN SPORTS XTRA 2', 'beIN Extra 2 HD', 'AR: beIN XTRA2'],
    'bein:en1': ['beIN SPORTS EN 1', 'beIN Sports English 1 HD', 'beIN SPORTS 1 EN', 'EN: beIN SPORTS 1'],
    'bein:4k': ['beIN SPORTS 4K', 'AR: BEIN 4K UHD', 'beIN 4K'],
    'thmanyah:1': ['Thmanyah 1', 'KSA: THMANYAH 1 HD', 'ثمانية 1', 'Thamanya 1 FHD', 'ثمانيه ١'],
  };
  for (final e in names.entries) {
    for (final n in e.value) {
      test('$n is ${e.key}', () => expect(sportsChannel(n)?.id, e.key));
    }
  }

  for (final n in [
    'TR: beIN SPORTS 1 HD', 'beIN Sports 1 Turkey', 'FR - BEIN SPORTS 1 FHD', 'beIN SPORTS 1 France', 'US: beIN SPORTS', 'AU: beIN SPORTS 1', 'ES| beIN SPORTS 1',
    'beIN SPORTS NEWS', 'beIN MOVIES 1', 'beIN SERIES 2 HD', 'beIN DRAMA', 'beIN JUNIOR', 'Being Human 1', 'Berlin 1', 'SSC 1 HD', 'Sky Sports 1', 'Al Jazeera', 'MBC 1',
    'Beinette 1', 'beIN SPORTS', 'رياضة 1',
  ]) {
    test('$n is left out', () => expect(sportsChannel(n), isNull));
  }

  test('the category decides when the name says nothing', () {
    expect(sportsChannel('beIN SPORTS 1', category: 'TURKEY SPORTS'), isNull);
    expect(sportsChannel('beIN SPORTS 1', category: 'FR | SPORT'), isNull);
    expect(sportsChannel('beIN SPORTS 1', category: 'AR | BEIN SPORTS')?.sure, isTrue);
    expect(sportsChannel('beIN SPORTS 1', category: 'SPORTS')?.sure, isFalse);
  });

  test('Arabic ones come first, then the better quality', () {
    const cats = [Category('1', 'SPORTS'), Category('2', 'AR | BEIN SPORTS'), Category('3', 'AR | BEIN 4K')];
    const list = [
      Channel(id: 'a', name: 'beIN SPORTS 1 4K', categoryId: '1'),
      Channel(id: 'b', name: 'beIN SPORTS 1 HD', categoryId: '2'),
      Channel(id: 'c', name: 'beIN SPORTS 1 4K', categoryId: '3'),
      Channel(id: 'd', name: 'beIN SPORTS 2 HD', categoryId: '2'),
    ];
    final found = sportsIn(groupChannels(list, cats), {for (final c in cats) c.id: c.name});
    expect(found['bein:1']!.map((g) => g.variants.first.channel.id), ['c', 'b', 'a']);
    expect(found['bein:2']!.length, 1);
  });
}
