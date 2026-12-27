import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Channel ch(String id, String name, [String cat = '1']) => Channel(id: id, name: name, categoryId: cat);

void main() {
  test('reads the quality from a name', () {
    expect(qualityOf('News 1 FHD'), Quality.fhd);
    expect(qualityOf('News 1 (HD)'), Quality.hd);
    expect(qualityOf('News 1 ᶠᴴᴰ'), Quality.fhd);
    expect(qualityOf('News 1 4K HEVC'), Quality.uhd);
    expect(qualityOf('Hydro HDTV'), Quality.normal);
  });

  test('joins variants of a channel, best first', () {
    final g = groupChannels([ch('1', 'News 1 SD'), ch('2', 'NEWS 1 | FHD'), ch('3', 'News 1 [HD]'), ch('4', 'News 2 HD')],
        const [Category('1', 'News')]);
    expect(g.map((x) => x.variants.length), [3, 1]);
    expect(g.first.variants.map((v) => v.channel.id), ['2', '3', '1']);
    expect(g.first.name, 'News 1');
  });

  test('joins across quality categories but not across countries', () {
    const cats = [Category('1', 'Sport FHD'), Category('2', 'Sport HD'), Category('3', 'Italy')];
    final g = groupChannels([ch('1', 'Sport 1 FHD', '1'), ch('2', 'Sport 1 HD', '2'), ch('3', 'Sport 1 HD', '3')], cats);
    expect(g.map((x) => x.variants.length), [2, 1]);
  });

  test('keeps a name that is only a quality word, and Arabic names', () {
    expect(displayName('HD'), 'HD');
    expect(displayName('الأخبار HD'), 'الأخبار');
  });
}
