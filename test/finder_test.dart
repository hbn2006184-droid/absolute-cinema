import 'dart:convert';

import 'package:absolute_cinema/data/finder.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/street.dart';
import 'package:absolute_cinema/sync/visit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A title as a list would hold it.
Title _listed(TitleKind kind, String id, String raw, {int? year, int? tmdb}) {
  final (name, y) = cleanTitle(raw);
  return Title(kind: kind, id: id, key: titleKey(kind, name, y ?? year), name: name, rawName: raw, year: y ?? year, tmdbId: tmdb, categoryId: '1');
}

/// A guest whose source has [mine], with TMDB knowing [names] for number 7.
Future<(AppState, Visit)> _guest(List<Title> mine, {List<String> names = const [], Map<String, int> infoSays = const {}, List<Map<String, Object?>> search = const []}) async {
  http.Response say(Object o) => http.Response.bytes(utf8.encode(jsonEncode(o)), 200);
  final store = Store.memory();
  final s = AppState(store)
    ..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'), client: MockClient((r) async {
      final id = r.url.queryParameters['series_id'] ?? r.url.queryParameters['vod_id'];
      return say({'info': {if (infoSays[id] case final n?) 'tmdb_id': '$n'}, 'episodes': {}});
    }))
    ..tmdb = TmdbClient('a' * 32, store, client: MockClient((r) async => r.url.path.contains('/search/')
        ? say({'results': search})
        : r.url.path.endsWith('/7')
            ? say({'id': 7, 'name': names.firstOrNull ?? '', 'alternative_titles': {'results': [for (final n in names.skip(1)) {'title': n}]}, 'translations': {'translations': []}})
            : http.Response('', 404)));
  const cats = [Category('1', 'x')];
  for (final k in TitleKind.values) {
    store.saveTitles(s.source, k, cats, mine.where((t) => t.kind == k).toList());
  }
  s.apply(const [], {for (final k in TitleKind.values) k: mine.where((t) => t.kind == k).toList()}, const {TitleKind.movie: cats, TitleKind.series: cats});
  return (s, Visit(s, const Viewer(id: 'h', name: 'علي', avatar: 'fox')));
}

ShowAbout _host(Title t, {int? tmdb, double seconds = 2700}) =>
    ShowAbout(kind: t.kind, key: t.key, name: t.name, year: t.year, tmdbId: tmdb, copy: t.rawName, season: 1, episode: 1, nth: 1, seconds: seconds);

void main() {
  test('names that are one name', () {
    for (final (a, b) in const [
      ('Harry Potter', 'EN| Harry Potter (2026)'), ('Harry Potter', '[EN] Harry Potter S01'), ('Mission: Impossible', 'Mission Impossible'),
      ('The Batman', 'Batman'), ('Fast & Furious', 'Fast and Furious'), ("Ocean's Eleven", 'Oceans Eleven'),
      ('Rocky II', 'Rocky 2'), ('Eşref Tek', 'ESREF TEK'), ('أشرف تك', 'مسلسل اشرف تك مترجم'), ('أحلام المدينة', 'احلام المدينه'), ('WALL-E', 'WALL·E'),
      ('Spider-Man: No Way Home', 'Spider Man No Way Home 4K'), ('أشرف تك', 'أشرف تك الموسم 1'), ('Dune: Part Two', '[TR] Dune Part Two'),
    ]) {
      expect(likeness(a, b), Likeness.same, reason: '$a / $b');
    }
  });

  test('names that sound alike, in one alphabet or two', () {
    for (final (a, b) in const [
      ('أشرف تك', 'أشرف تيك'), ('Eşref Tek', 'أشرف تيك'), ('Eşref Tek', 'اشرف تك'), ('Harry Potter', 'هاري بوتر'), ('Breaking Bad', 'بريكنغ باد'), //
      ('Prisoners', 'Prisonners'), ('Squid Game', 'سكويد غيم'),
    ]) {
      expect(likeness(a, b), Likeness.likely, reason: '$a / $b');
    }
  });

  test('a part of a name only may be it, and others are not', () {
    expect(likeness('Harry Potter', "Harry Potter and the Philosopher's Stone"), Likeness.maybe);
    expect(likeness('هاري بوتر', "Harry Potter and the Philosopher's Stone"), Likeness.maybe);
    for (final (a, b) in const [
      ('Rocky 2', 'Rocky 3'), ('Eşref Rüya', 'Eşref Tek'), ('حلم أشرف', 'أشرف تك'), ('Prisoners', 'Prison Break'), ('Dune', 'June'), ('The Boys', 'The Bear'), //
      ('Saw', 'Saw X'), ('قطار الجنوب', 'قطار الشمال'),
    ]) {
      expect(likeness(a, b).index, lessThan(Likeness.likely.index), reason: '$a / $b');
    }
  });

  test('episodes meet however a list counts them', () {
    Episode e(int s, int n) => Episode(id: '$s-$n', season: s, number: n, title: '');
    final seasons = [for (var s = 1; s <= 3; s++) for (var n = 1; n <= 10; n++) e(s, n)], through = [for (var n = 1; n <= 30; n++) e(1, n)];
    final on = [for (var s = 1; s <= 3; s++) for (var n = 1; n <= 10; n++) e(s, (s - 1) * 10 + n)];
    expect(seasons[episodeAt(seasons, 2, 3, 13)].id, '2-3');
    expect(through[episodeAt(through, 2, 3, placeOfEpisode(seasons, e(2, 3)))].id, '1-13');
    expect(seasons[episodeAt(seasons, 1, 25, placeOfEpisode(through, e(1, 25)))].id, '3-5');
    expect(on[episodeAt(on, 2, 3, 13)].id, '2-13');
    // Not there yet, or not to be told: never another one instead.
    expect(episodeAt([...seasons]..removeLast(), 3, 10, 30), -1);
    expect(episodeAt(seasons, 4, 1, 31), -1);
    expect(episodeAt([e(1, 1), e(1, 3)], 2, 1, 2), -1);
    expect(episodeAt(through, 2, 3, 0), -1);
    expect(placeOfEpisode(seasons, e(0, 1)), 0);
  });

  test("Ashraf Tek and the new Harry Potter are found in another source's words", () async {
    const s = TitleKind.series;
    final others = [_listed(s, '90', 'حلم أشرف'), _listed(s, '91', 'Esref Ruya (2025)'), _listed(s, '92', 'Harry Potter: Wizards of Baking (2024)'), _listed(s, '93', 'هاري هول 2026')];
    for (final (host, mine, names) in [
      ('أشرف تك', 'أشرف تيك', const <String>[]), ('أشرف تك', 'TR| Esref Tek (2026)', const <String>[]), ('Eşref Tek (2026)', 'مسلسل اشرف تيك مترجم', const <String>[]),
      ('أشرف تك', 'Ashraf The Beginning', const ['Eşref Tek', 'Ashraf: The Beginning']), ('Harry Potter (2026)', 'هاري بوتر', const <String>[]),
      ('هاري بوتر', '[EN] HARRY POTTER S01 (2026)', const <String>[]), ('Harry Potter (2026)', "Harry Potter and the Philosopher's Stone (2026)", const <String>[]),
      ('هاري بوتر 2026', 'Harry Potter and the Sorcerers Stone', const ['Harry Potter', "Harry Potter and the Sorcerer's Stone"]),
    ]) {
      final (_, v) = await _guest([...others, _listed(s, '1', mine)], names: names);
      expect((await v.find(_host(_listed(s, 'h', host), tmdb: 7)))?.id, '1', reason: '$host / $mine');
    }
  });

  test("the film's number settles what names can't", () async {
    const s = TitleKind.series;
    final mine = [_listed(s, '1', 'Harry Potter and the Stone'), _listed(s, '2', 'Harry Potter Reunion')];
    final (_, a) = await _guest(mine, infoSays: const {'1': 7, '2': 8});
    expect((await a.find(_host(_listed(s, 'h', 'Harry Potter'), tmdb: 7)))?.id, '1');
    // The list itself gives the number, under a name nobody would guess.
    final (_, b) = await _guest([_listed(s, '5', 'HP New', tmdb: 7)]);
    expect((await b.find(_host(_listed(s, 'h', 'Harry Potter'), tmdb: 7)))?.id, '5');
  });

  test('what can not be told is asked, and asked once', () async {
    const m = TitleKind.movie;
    final (app, v) = await _guest([_listed(m, '1', 'Harry Potter 1 Extended'), _listed(m, '2', 'Harry Potter Collection')]);
    final about = _host(_listed(m, 'h', 'Harry Potter (2001)'), tmdb: 7);
    expect(await v.find(about), isNull);
    expect(v.maybe!.map((t) => t.id).toSet(), {'1', '2'});
    v
      ..show = Show(item: 'x', about: about, pos: 0, at: 0, playing: true)
      ..remember(app.byKey(_listed(m, '2', 'Harry Potter Collection').key)!);
    expect((await v.find(about))?.id, '2');
    expect((await Visit(app, v.host).find(about))?.id, '2');
    // Nothing like it at all.
    expect(await v.find(_host(_listed(m, 'h', 'Prisoners (2013)'), tmdb: 9)), isNull);
    expect(v.maybe, isEmpty);
  });

  test('a remake of another year is not taken for the film', () async {
    const m = TitleKind.movie;
    final (_, v) = await _guest([_listed(m, '1', 'Dune (1984)')]);
    expect(await v.find(_host(_listed(m, 'h', 'Dune (2021)'), tmdb: 7)), isNull);
    expect(v.maybe!.single.id, '1');
  });
}
