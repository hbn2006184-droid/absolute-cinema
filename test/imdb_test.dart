import 'dart:async';
import 'dart:convert';

import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/imdb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Title film(String name) => Title(kind: TitleKind.movie, id: name, key: titleKey(TitleKind.movie, name, 2020), name: name, year: 2020, rating: 9.9);

void main() {
  test('ratings are packed, found again, and asked for once', () async {
    final all = await Imdb.pack(Stream.fromIterable(
        ['tconst\taverageRating\tnumVotes', 'tt10872600\t8.1\t1000000', 'tt0111161\t9.3\t3100000', 'tt0000009\t10.0\t7', 'broken']));
    expect(all.length, 2, reason: 'seven votes say nothing');

    var asked = 0, down = true;
    final store = Store.memory();
    final s = AppState(store);
    s.tmdb = TmdbClient('x' * 40, store, client: MockClient((r) async {
      asked++;
      if (down) return http.Response('', 500);
      if (r.url.path.endsWith('external_ids')) return http.Response(jsonEncode({'imdb_id': r.url.path.contains('/5/') ? 'tt0111161' : null}), 200);
      final name = r.url.queryParameters['query'];
      return http.Response(jsonEncode({'results': [{'id': name == 'Known' ? 5 : 6, 'title': name, 'release_date': '2020-01-01'}]}), 200);
    }));
    expect(s.imdb.of(film('Known')), isNull);
    expect(asked, 0, reason: 'nothing to look into yet');
    s.imdb.pose(all);

    // No connection is not an answer.
    expect(await s.imdb.ask(film('Known')), isNull);
    expect(store.imdbNumbers(), isEmpty);
    down = false;
    expect(await s.imdb.ask(film('Known')), (rating: 9.3, votes: 3100000));
    expect(await s.imdb.ask(film('Nobody')), isNull);
    expect(store.imdbNumbers().values, unorderedEquals([161 + 111000, 0]));
    asked = 0;
    expect(s.imdb.of(film('Known'))?.rating, 9.3);
    expect(s.imdb.of(film('Nobody')), isNull);
    expect(asked, 0);

    // A title on the screen: its number comes by itself, and whoever shows it hears of it.
    final told = Completer<void>();
    s.imdb.addListener(told.complete);
    s.imdb.forget(film('Known'));
    expect(s.imdb.of(film('Known')), isNull);
    await told.future.timeout(const Duration(seconds: 2));
    expect(s.imdb.of(film('Known'))?.rating, 9.3);
  });
}
