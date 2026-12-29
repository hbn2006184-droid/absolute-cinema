import 'dart:convert';
import 'dart:math';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/suggest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Title film(int i, {double rating = 9.8, TitleKind kind = TitleKind.movie, String genre = 'Drama'}) {
  final name = 'Film $i';
  return Title(kind: kind, id: '$i', key: titleKey(kind, name, 2020), name: name, rawName: name, poster: 'p', rating: rating, year: 2020, genre: genre);
}

void main() {
  late List<Uri> asked;

  /// The source has films 0–39. TMDB knows films 0–19 as good and films 900+ that the source lacks.
  (AppState, Suggest) ready({bool tmdb = true, int good = 20}) {
    final store = Store.memory();
    final s = AppState(store)..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'));
    asked = [];
    if (tmdb) {
      s.tmdb = TmdbClient('x' * 40, store, client: MockClient((r) async {
        asked.add(r.url);
        if (r.url.path.endsWith('keyword')) return http.Response(jsonEncode({'results': [{'id': 76, 'name': 'sweet revenge'}, {'id': 77, 'name': 'revenge'}]}), 200);
        final page = int.parse(r.url.queryParameters['page'] ?? '1');
        final list = page > 1 ? const <Object>[] : [
          for (final i in [for (var i = 0; i < good; i++) i, 900, 901])
            {'id': 5000 + i, 'title': 'Film $i', 'name': 'Film $i', 'release_date': '2020-02-02', 'first_air_date': '2020-02-02', 'vote_average': 7.9, 'vote_count': 4000, 'poster_path': '/a.jpg'},
        ];
        return http.Response(jsonEncode({'results': list}), 200);
      }));
    }
    s.apply(const [], {
      TitleKind.movie: [for (var i = 0; i < 40; i++) film(i, rating: i < 20 ? 6 : 9.8)],
      TitleKind.series: [for (var i = 0; i < 10; i++) film(i, kind: TitleKind.series, genre: i.isEven ? 'Horror' : 'Drama')],
    }, const {});
    return (s, Suggest(s, random: Random(1)));
  }

  test('only titles many people rated well, and only from the source', () async {
    final (_, g) = ready();
    final seen = <String>{};
    for (var i = 0; i < 6; i++) {
      for (final p in await g.next(3)) {
        seen.add(p.title.name);
        expect((p.rating, p.votes, p.title.available), (7.9, 4000, true));
      }
    }
    final numbers = seen.map((n) => int.parse(n.split(' ').last));
    expect(numbers.every((n) => n < 20), isTrue, reason: 'a 9.8 from the source alone means nothing');
    expect(seen.length, 18, reason: 'nothing comes twice before all were shown');
  });

  test('asks TMDB for the words on the sign', () async {
    final (s, g) = ready();
    g.ask(kind: TitleKind.movie, taste: tastes.firstWhere((t) => t.name == 'أكشن'), span: spansOf(TitleKind.movie)[2]);
    await g.next(3);
    final q = asked.first.queryParameters;
    expect(asked.first.path, '/3/discover/movie');
    expect((q['with_genres'], q['with_runtime.lte'], q['vote_average.gte'], q['vote_count.gte']), ('28', '120', '7.0', '1000'));
    // The sign says the same the next time.
    final again = Suggest(s);
    expect((again.kind, again.taste.name, again.span.name), (TitleKind.movie, 'أكشن', 'أقل من ساعتين'));
    // Changing to series keeps a time that fits series.
    g.ask(kind: TitleKind.series);
    expect(g.span.name, 'حلقته أقل من 45 د');
  });

  test('a language with few ratings asks for fewer of them', () async {
    final (s, g) = ready();
    g.ask(kind: TitleKind.movie, taste: tastes.first, tongue: tongues.firstWhere((t) => t.name == 'عربي'));
    await g.next(3);
    final q = asked.first.queryParameters;
    expect((q['with_original_language'], q['vote_count.gte'], q['vote_average.gte']), ('ar', '12', '7.0'));
    expect(Suggest(s).tongue.code, 'ar');
  });

  test('the second line narrows by year, story and fame', () async {
    final (s, g) = ready();
    g.ask(kind: TitleKind.movie, era: eras.firstWhere((e) => e.name == 'التسعينات'), subject: subjects.firstWhere((x) => x.name == 'انتقام'), fame: Fame.hidden);
    expect(g.narrowed, isTrue);
    expect((await g.next(3)).length, 3);
    expect((asked.first.path, asked.first.queryParameters['query']), ('/3/search/keyword', 'revenge'));
    final q = asked.firstWhere((u) => u.path.contains('discover')).queryParameters;
    expect((q['primary_release_date.gte'], q['primary_release_date.lte'], q['with_keywords'], q['vote_count.lte']), ('1990-01-01', '1999-12-31', '77', '1000'));
    final again = Suggest(s);
    expect((again.era.name, again.subject.name, again.fame), ('التسعينات', 'انتقام', Fame.hidden));
  });

  test('a kind TMDB has no number for is found in the words of the source', () async {
    final (_, g) = ready();
    g.ask(kind: TitleKind.series, taste: tastes.firstWhere((t) => t.name == 'رعب'));
    final got = await g.next(5);
    expect(got.length, 5);
    expect(got.every((p) => int.parse(p.title.id).isEven), isTrue);
  });

  test('skips what was watched, and never fills up with bad ones', () async {
    final (s, g) = ready(good: 4);
    await s.setSeen(film(0), true);
    await s.setSeen(film(1), true);
    expect((await g.next(3)).map((p) => p.title.name).toSet(), {'Film 2', 'Film 3'});
    final (_, none) = ready(good: 0);
    expect(await none.next(3), isEmpty);
  });

  test('without TMDB it uses the rating of the source, but not perfect ones', () async {
    final (_, g) = ready(tmdb: false);
    expect(await g.next(3), isEmpty);
  });
}
