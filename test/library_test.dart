import 'dart:convert';

import 'package:absolute_cinema/data/genres.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('reads name and year out of a movie title', () {
    expect(cleanTitle('EN - The Long Night (2024) FHD مترجم'), ('The Long Night', 2024));
    expect(cleanTitle('1917'), ('1917', null));
    expect(cleanTitle('Runner 2049 (2017)'), ('Runner 2049', 2017));
    expect(cleanTitle('حارس المنارة 2025'), ('حارس المنارة', 2025));
  });

  test('versions of a movie share a key', () {
    final list = parseMovies(jsonEncode([
      {'stream_id': 1, 'name': 'Red Sand (2025) FHD', 'rating': '7.5', 'added': '10', 'container_extension': 'mkv'},
      {'stream_id': '2', 'name': 'RED SAND 2025 4K', 'rating': null, 'tmdb': 0},
    ]));
    expect(list[0].key, list[1].key);
    expect((list[0].ext, list[0].rating, list[1].ext, list[1].tmdbId), ('mkv', 7.5, 'mp4', null));
  });

  test('reads seasons, whichever shape the source uses', () {
    Map<String, Object> e(int id, int s, int n) => {'id': '$id', 'season': s, 'episode_num': n, 'title': 'x'};
    final a = parseDetails(jsonEncode({'info': {'plot': 'p', 'cast': 'A, B', 'youtube_trailer': 'https://youtu.be/abcdefghijk'},
      'episodes': {'2': [e(3, 2, 1)], '1': [e(2, 1, 2), e(1, 1, 1)]}}));
    expect(a.episodes.map((x) => x.id), ['1', '2', '3']);
    expect(a.seasons, [1, 2]);
    expect((a.trailer, a.cast.length), ('abcdefghijk', 2));
    expect(parseDetails(jsonEncode({'info': <Object>[], 'episodes': [[e(1, 1, 1)]]})).episodes.length, 1);
  });

  test('understands a search in plain words', () {
    final q = SmartQuery('فلم رعب جديد مترجم');
    expect((q.kind, q.genre?.name, q.fresh, q.subtitled), (TitleKind.movie, 'رعب', true, true));
    expect(q.words, isEmpty);
    const t = Title(kind: TitleKind.movie, id: '1', key: 'movie/dark house/2025', name: 'Dark House', rawName: 'Dark House مترجم', genre: 'Horror');
    expect(q.matches(t, ''), isTrue);
    expect(SmartQuery('dark').matches(t, ''), isTrue);
    expect(SmartQuery('مسلسل رعب').matches(t, ''), isFalse);
  });

  test('keeps progress and my list through a refresh', () {
    final s = Store.memory();
    const p = Progress(kind: TitleKind.movie, itemId: '1', titleKey: 'k', titleId: '1', position: 100, duration: 1000, done: false, at: 5);
    s.saveProgress('src', p);
    s.setInMyList('src', 'k', true);
    s.saveTitles('src', TitleKind.movie, const [Category('9', 'Drama')], const [Title(kind: TitleKind.movie, id: '1', key: 'k', name: 'K', year: 2020)]);
    expect(s.progress('src').single.position, 100);
    expect(s.myList('src'), ['k']);
    expect((s.titles('src', TitleKind.movie).single.year, s.titles('src', TitleKind.series).length), (2020, 0));
    expect(s.categories('src', 'movie').single.name, 'Drama');
    expect(s.categories('src'), isEmpty);
    s.close();
  });

  test('matches TMDB only when name and year agree', () async {
    final db = TmdbClient('t', Store.memory(), client: MockClient((r) async {
      return http.Response(jsonEncode({'results': [
        {'id': 1, 'title': 'Red Sand Returns', 'release_date': '2025-01-01'},
        {'id': 2, 'title': 'Red Sand', 'release_date': '1990-01-01'},
        {'id': 3, 'title': 'Red Sand', 'release_date': '2024-12-20'},
      ]}), 200);
    }));
    Title t(int? y) => Title(kind: TitleKind.movie, id: 'x', key: 'x', name: 'Red Sand', year: y);
    expect(await db.find(t(2025)), 3);
    expect(await db.find(t(2010)), null);
    expect(await db.find(t(null)), null);
  });

  test('accepts the short key and the long token, and keeps the key out of the cache', () async {
    final sent = <http.Request>[];
    final store = Store.memory();
    TmdbClient db(String t) => TmdbClient(TmdbClient.tidy(t), store, client: MockClient((r) async {
          sent.add(r);
          return http.Response(jsonEncode({'results': <Object>[]}), 200);
        }));
    const key = '0123456789abcdef0123456789abcdef';
    expect(await db(' $key\n').accepted(), isTrue);
    expect(sent.last.url.queryParameters['api_key'], key);
    expect(sent.last.headers.containsKey('Authorization'), isFalse);
    expect(await db('Bearer aaa.bbb.ccc').accepted(), isTrue);
    expect(sent.last.headers['Authorization'], 'Bearer aaa.bbb.ccc');
    await db(key).trending(TitleKind.movie);
    expect(sent.last.url.queryParameters, {'language': 'en', 'api_key': key});
    final before = sent.length;
    await db('aaa.bbb.ccc').trending(TitleKind.movie); // Same answer from the cache: its name has no key in it.
    expect(sent.length, before);
    final refused = TmdbClient(key, store, client: MockClient((_) async => http.Response('', 401)));
    expect(await refused.accepted(), isFalse);
  });

  test('reads cast, director and the best trailer from TMDB', () {
    final d = TmdbClient.parseDetails(TitleKind.movie, {
      'id': 7, 'overview': '', 'runtime': 108, 'release_date': '2025-02-01',
      'translations': {'translations': [{'iso_639_1': 'en', 'data': {'overview': 'English plot'}}]},
      'credits': {'cast': [{'name': 'A', 'character': 'B', 'profile_path': '/a.jpg'}], 'crew': [{'job': 'Director', 'name': 'D'}]},
      'videos': {'results': [{'site': 'YouTube', 'type': 'Teaser', 'key': 'tease'}, {'site': 'YouTube', 'type': 'Trailer', 'official': true, 'key': 'main'}]},
    });
    expect((d.plot, d.director, d.trailer, d.minutes, d.cast.single.role), ('English plot', 'D', 'main', 108, 'B'));
  });
}
