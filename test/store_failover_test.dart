import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/state/failover.dart';
import 'package:flutter_test/flutter_test.dart';

ChannelVariant v(String id, Quality q) => ChannelVariant(Channel(id: id, name: id, categoryId: '1'), q);

void main() {
  test('catalogue refresh keeps favourites and order', () {
    final s = Store.memory();
    s.setFavorite('src', 'news/one', true);
    s.saveCatalogue('src', const [Category('1', 'News')], const [
      Channel(id: 'b', name: 'B', categoryId: '1'),
      Channel(id: 'a', name: 'A', categoryId: '1'),
    ]);
    s.saveCatalogue('src', const [Category('1', 'News')], const [Channel(id: 'c', name: 'C', categoryId: '1')]);
    expect(s.channels('src').map((c) => c.id), ['c']);
    expect(s.favorites('src'), {'news/one'});
    expect(s.channels('other'), isEmpty);
    expect(s.fetchedAt('src'), isNotNull);
    s.close();
  });

  test('three failures hide a channel and one success brings it back', () {
    final s = Store.memory();
    s.reportFailure('src', 'x');
    s.reportFailure('src', 'x');
    expect(s.dead('src'), isEmpty);
    s.reportFailure('src', 'x');
    expect(s.dead('src'), {'x'});
    s.reportWorking('src', 'x');
    expect(s.dead('src'), isEmpty);
    s.close();
  });

  final all = [v('4k', Quality.uhd), v('fhd', Quality.fhd), v('hd', Quality.hd)];

  test('automatic starts below 4K and skips dead variants', () {
    expect(startingVariant(all, {}).channel.id, 'fhd');
    expect(startingVariant(all, {'fhd'}).channel.id, 'hd');
    expect(startingVariant([all.first], {}).channel.id, '4k');
    expect(startingVariant(all, {'4k', 'fhd', 'hd'}).channel.id, 'fhd');
  });

  test('retries twice, then goes down, then up, then gives up', () {
    final f = Failover(all, all[1], auto: true);
    final seen = <String>[];
    while (true) {
      final step = f.failed();
      if (step is Reconnect) seen.add('retry');
      if (step is SwitchTo) seen.add(step.variant.channel.id);
      if (step is GiveUp) break;
    }
    expect(seen, ['retry', 'retry', 'hd', 'retry', 'retry', '4k', 'retry', 'retry']);
  });

  test('a fixed quality is never changed', () {
    final f = Failover(all, all[0], auto: false);
    expect(f.failed(), isA<Reconnect>());
    expect(f.failed(), isA<Reconnect>());
    expect(f.failed(), isA<GiveUp>());
  });
}
