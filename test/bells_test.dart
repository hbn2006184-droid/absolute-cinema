import 'dart:convert';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/bells.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final login = parseLogin('sample.invalid', 'a', 'b');
  final source = login.sourceKey;
  Title show(String id, String key) => Title(kind: TitleKind.series, id: id, key: key, name: key.split('/')[1], categoryId: '1');
  final watched = show('1', 'series/watched/2025'), copy = show('9', 'series/watched/2025');
  final other = show('2', 'series/other/2025'), film = const Title(kind: TitleKind.movie, id: '3', key: 'movie/film/2025', name: 'film');

  late Store store;
  late Map<String, List<(int, int)>> held;
  late List<String> told, asked;
  var down = false;
  setUp(() {
    store = Store.memory()
      ..saveTitles(source, TitleKind.series, const [Category('1', 'x')], [watched, copy, other])
      ..saveTitles(source, TitleKind.movie, const [], [film]);
    held = {'1': [(1, 1), (1, 2)], '2': [(1, 1)], '9': [(1, 1), (1, 2)]};
    told = [];
    asked = [];
    down = false;
  });
  Future<bool> look() => findNews(
      store,
      XtreamClient(login, client: MockClient((r) async {
        if (down) throw http.ClientException('down');
        final id = r.url.queryParameters['series_id']!;
        asked.add(id);
        final seasons = <String, List<Object>>{};
        for (final (s, e) in held[id]!) {
          (seasons['$s'] ??= []).add({'id': '$id$s$e', 'season': s, 'episode_num': e});
        }
        return http.Response(jsonEncode({'info': <String, Object>{}, 'episodes': seasons}), 200);
      })),
      (t, text) async => told.add('${t.name}: $text'));

  test('only series being watched ring, unless the viewer said otherwise', () {
    expect(store.ringing(source), isEmpty);
    store
      ..setSeen(source, watched.key, const [(1, 1)], true)
      ..setSeen(source, film.key, const [(0, 0)], true);
    expect(store.ringing(source).map((t) => t.id), ['1']);
    expect((store.rings(source, watched.key), store.rings(source, other.key)), (true, false));
    store
      ..setBell(source, watched.key, false)
      ..setBell(source, other.key, true);
    expect(store.ringing(source).map((t) => t.id), ['2']);
    expect((store.rings(source, watched.key), store.rings(source, other.key)), (false, true));
  });

  test('the copy being watched is the one asked about', () async {
    store.saveProgress(source, Progress(
        kind: TitleKind.series, itemId: '911', titleKey: watched.key, titleId: '9', season: 1, episode: 1,
        position: 5, duration: 100, done: false, at: DateTime.now().microsecondsSinceEpoch));
    await look();
    expect(asked, ['9']);
  });

  test('news comes once, and never for what was there or seen', () async {
    store.setSeen(source, watched.key, const [(1, 1)], true);
    expect(await look(), isTrue);
    expect(told, isEmpty, reason: 'the first look only learns');
    held['1']!.add((1, 3));
    await look();
    expect(told, ['watched: نزلت الحلقة 3 من الموسم 1']);
    await look();
    expect(told, hasLength(1));
    held['1']!.addAll([(1, 4), (2, 1), (2, 2), (0, 1)]);
    store.setSeen(source, watched.key, const [(1, 4)], true);
    await look();
    expect(told.last, 'watched: نزلت حلقتين جديدات، آخرها الحلقة 2 من الموسم 2');
  });

  test('a source that does not answer loses no news', () async {
    store.setSeen(source, watched.key, const [(1, 1)], true);
    await look();
    held['1']!.add((1, 3));
    down = true;
    expect(await look(), isFalse);
    down = false;
    await look();
    expect(told, hasLength(1));
  });
}
