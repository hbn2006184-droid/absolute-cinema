import 'dart:convert';

import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/subtitles_client.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/health.dart';
import 'package:absolute_cinema/state/prefs.dart';
import 'package:absolute_cinema/state/tuning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';

const _show = Title(kind: TitleKind.series, id: 's1', key: 'series/show/2025', name: 'Show', year: 2025, categoryId: '1', added: 10);
const _film = Title(kind: TitleKind.movie, id: 'm1', key: 'movie/red sand/2025', name: 'Red Sand', rawName: 'Red Sand FHD مترجم', categoryId: '1');
const _film4k = Title(kind: TitleKind.movie, id: 'm2', key: 'movie/red sand/2025', name: 'Red Sand', rawName: 'Red Sand 4K مدبلج', categoryId: '1');
const _arabic = Title(kind: TitleKind.movie, id: 'm3', key: 'movie/أحلام المدينة/2020', name: 'أحلام المدينة', categoryId: '1');

final _episodes = [
  for (var s = 1; s < 3; s++)
    for (var e = 1; e < 4; e++) Episode(id: '$s$e', season: s, number: e, title: ''),
];

AppState _state([Store? store]) => AppState(store ?? Store.memory())
  ..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'), client: MockClient((_) async => http.Response('', 500)))
  ..apply(const [], const {TitleKind.movie: [_film, _film4k, _arabic], TitleKind.series: [_show]},
      const {TitleKind.movie: [Category('1', 'x')], TitleKind.series: [Category('1', 'x')]});

Progress _at(Episode e, int pos, {bool done = false}) => Progress(
    kind: TitleKind.series, itemId: e.id, titleKey: _show.key, titleId: 's1', season: e.season, episode: e.number,
    position: pos, duration: 3000, done: done, at: DateTime.now().microsecondsSinceEpoch);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('finishing an episode marks it and lines up the next one', () {
    final s = _state();
    s.store.setEpisodeCount(s.source, _show.key, 6);
    s.saveProgress(_at(_episodes[0], 2800, done: true), title: _show, episodes: _episodes);
    s.reloadPersonal();
    expect(s.episodeSeen(_show, _episodes[0]), isTrue);
    final w = s.watchedOf(_show);
    expect((w.all, w.done, w.total), (false, 1, 6));
    final (_, next) = s.resumeItems.single;
    expect((next.upNext, next.season, next.episode, next.itemId), (true, 1, 2, '12'));
  });

  test('the last episode finishes the series and leaves nothing to continue', () {
    final s = _state();
    s.store.setEpisodeCount(s.source, _show.key, 6);
    s.setEpisodesSeen(_show, _episodes, _episodes.take(5), true);
    expect(s.resumeItems.single.$2.itemId, '23');
    s.saveProgress(_at(_episodes[5], 2900, done: true), title: _show, episodes: _episodes);
    s.reloadPersonal();
    expect(s.watchedOf(_show).all, isTrue);
    expect(s.resumeItems, isEmpty);
    // New episodes arrive: no longer finished, and it shows as new.
    s.store.setEpisodeCount(s.source, _show.key, 7);
    s.reloadPersonal();
    expect(s.watchedOf(_show).all, isFalse);
  });

  test('watching again does not take the mark away; the viewer can', () {
    final s = _state();
    s.setEpisodesSeen(_show, _episodes, [_episodes[0]], true);
    s.saveProgress(_at(_episodes[0], 400), title: _show, episodes: _episodes);
    s.reloadPersonal();
    expect(s.episodeSeen(_show, _episodes[0]), isTrue);
    s.setEpisodesSeen(_show, _episodes, [_episodes[0]], false);
    expect(s.episodeSeen(_show, _episodes[0]), isFalse);
    expect(s.watchedOf(_show).done, 0);
    expect(s.resumeItems, isEmpty);
  });

  test('a movie mark covers every version', () async {
    final s = _state();
    await s.setSeen(_film, true);
    expect(s.watchedOf(_film4k).all, isTrue);
    await s.setSeen(_film4k, false);
    expect(s.watchedOf(_film).all, isFalse);
  });

  test('a stop is shared between versions unless switched off', () {
    final s = _state();
    s.saveProgress(const Progress(
        kind: TitleKind.movie, itemId: 'm1', titleKey: 'movie/red sand/2025', titleId: 'm1', position: 900, duration: 6000, done: false, at: 1));
    expect(s.placeFor(_film4k, null)?.position, 900);
    s.prefs.set(Flag.sharePlace, false);
    expect(s.placeFor(_film4k, null), isNull);
    expect(s.placeFor(_film, null)?.position, 900);
  });

  test('a paused history keeps nothing', () {
    final s = _state()..prefs.set(Flag.pauseHistory, true);
    s
      ..saveProgress(_at(_episodes[0], 2900, done: true), title: _show, episodes: _episodes)
      ..logWatching(TitleKind.series, '', 60)
      ..reloadPersonal();
    expect(s.progress, isEmpty);
    expect(s.watchedOf(_show).done, 0);
    expect(s.store.secondsPerDay(s.source, '2000-01-01'), isEmpty);
  });

  test('finished titles from earlier versions of the app keep their mark', () {
    final db = sqlite3.openInMemory();
    Store(db).saveProgress('src', _at(_episodes[1], 2900, done: true));
    db.execute('DROP TABLE seen');
    expect(Store(db).seen('src')[_show.key]!.keys, [(1, 2)]);
  });

  test('picks the version the settings ask for', () {
    final s = _state();
    expect(s.bestVersion(_film4k).id, 'm1');
    s.prefs.choose(Pick.version, 'dub');
    expect(s.bestVersion(_film).id, 'm2');
  });

  test('the copy put in the list is the one that comes back', () {
    final s = _state();
    expect(s.shelf(TitleKind.movie).inCategory['1']!.length, 2);
    s.toggleMyList(_film4k);
    expect(s.myTitles.single.id, 'm2');
    expect(s.bestVersion(_film).id, 'm2');
    s.reloadPersonal();
    expect(s.myTitles.single.id, 'm2');
    s.keepCopy(_film);
    expect(s.byKey(_film.key)!.id, 'm1');
    // It travels with the other marks.
    expect(s.store.unsent().where((i) => i.kind == 'quality').single.data, {'channel': 'm1'});
  });

  test('a title stands in every category that has a copy of it, as that copy', () {
    const dub = Title(kind: TitleKind.series, id: 'a', key: 'series/x/', name: 'X', rawName: 'X مدبلج', categoryId: '1');
    const sub = Title(kind: TitleKind.series, id: 'b', key: 'series/x/', name: 'X', rawName: 'X', categoryId: '2');
    final s = _state()
      ..apply(const [], const {TitleKind.series: [dub, sub]}, const {TitleKind.series: [Category('1', 'مدبلج'), Category('2', 'تركي مترجم')]});
    expect(s.series.inCategory['1']!.single.id, 'a');
    expect(s.series.inCategory['2']!.single.id, 'b');
    expect(s.byKey('series/x/')!.id, 'b');
  });

  test('search forgives spelling', () {
    final s = _state();
    expect(s.searchTitles('احلام المدينه').single.id, 'm3');
    expect(s.searchTitles('red snad').map((t) => t.key).toSet(), {_film.key});
    expect(s.searchTitles('blue ocean'), isEmpty);
    expect((nearly('sand', 'snad', 1), nearly('sand', 'song', 1)), (true, false));
  });

  test('hidden categories stay in the list for the settings', () {
    final s = _state()..allCategories = const {'live': [Category('1', 'a'), Category('2', 'b'), Category('3', 'c')]};
    s.store.setSetting('cats_order:${s.source}:live', jsonEncode(['3', '1']));
    expect(s.orderedCategories('live').map((c) => c.id), ['3', '1', '2']);
    s.store.setSetting('cats_hidden:${s.source}:live', jsonEncode(['2']));
    expect(s.hiddenCategories('live'), {'2'});
  });

  test('reads a person and everything they did', () {
    final p = TmdbClient.parsePerson({
      'id': 5, 'name': 'A', 'biography': '', 'birthday': '1970-06-15',
      'translations': {'translations': [{'iso_639_1': 'en', 'data': {'biography': 'Bio'}}]},
      'combined_credits': {
        'cast': [
          {'id': 1, 'media_type': 'movie', 'title': 'One', 'vote_count': 5},
          {'id': 2, 'media_type': 'tv', 'name': 'Talk', 'genre_ids': [10767], 'vote_count': 900},
        ],
        'crew': [
          {'id': 1, 'media_type': 'movie', 'title': 'One', 'job': 'Director', 'vote_count': 5},
          {'id': 3, 'media_type': 'tv', 'name': 'Three', 'job': 'Creator', 'vote_count': 50},
          {'id': 4, 'media_type': 'movie', 'title': 'Four', 'job': 'Editor'},
        ],
      },
    });
    expect(p.about, 'Bio');
    expect(p.works.map((w) => (w.title.name, w.acted, w.directed)), [('Three', false, true), ('One', true, true)]);
    expect((p.age(DateTime(2026, 6, 14)), p.age(DateTime(2026, 6, 15))), (55, 56));
  });

  test('reads what the source says about the subscription', () async {
    XtreamClient c(Map<String, Object?> info) => XtreamClient(parseLogin('sample.invalid', 'a', 'b'),
        client: MockClient((_) async => http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active', ...info}}), 200)));
    final a = await c({'exp_date': '1893456000', 'max_connections': '1', 'active_cons': 1}).signIn();
    expect((a.expires, a.full), (DateTime.fromMillisecondsSinceEpoch(1893456000000), true));
    final b = await c({'exp_date': null}).signIn();
    expect((b.expires, b.full), (null, false));
    expect(AccountInfo(expires: DateTime(2026, 1, 8, 12)).daysLeft(DateTime(2026, 1, 1, 12)), 7);
  });

  test('says which side is slow', () {
    const ok = Duration(milliseconds: 80);
    expect(const Health(reply: ok, internet: 40e6, server: 3e6, serverTried: true).verdict, contains('السيرفر بطيء'));
    expect(const Health(reply: ok, internet: 3e6, server: 3e6, serverTried: true).verdict, contains('نتك بطيء'));
    expect(const Health(reply: ok, internet: 40e6, server: 30e6, serverTried: true).verdict, contains('زين'));
    expect(const Health(problem: 'x').verdict, contains('نتك'));
    expect(const Health(problem: 'x', internet: 9e6).verdict, contains('الاشتراك'));
  });

  test('finds intros among chapters', () {
    final list = parseIntros(jsonEncode([
      {'title': 'Part 1', 'time': 0},
      {'title': 'Opening', 'time': 60.5},
      {'title': 'Part 2', 'time': 150},
    ]));
    expect(list, [(const Duration(milliseconds: 60500), const Duration(seconds: 150))]);
    expect(parseIntros(''), isEmpty);
  });

  test('asks for subtitles by TMDB number and reads the answer', () async {
    late http.Request sent;
    final c = SubtitlesClient('k', client: MockClient((r) async {
      sent = r;
      return http.Response(jsonEncode({'data': [
        {'attributes': {'release': 'A', 'language': 'ar', 'download_count': 3, 'files': [{'file_id': 7}]}},
        {'attributes': {'release': 'B', 'language': 'ar', 'download_count': 9, 'files': [{'file_id': 8}]}},
        {'attributes': {'files': <Object>[]}},
      ]}), 200);
    }));
    final list = await c.find(language: 'ar', name: 'X', tmdbId: 4, season: 1, episode: 2);
    expect(list.map((s) => s.fileId), [8, 7]);
    expect(sent.url.queryParameters, {'episode_number': '2', 'languages': 'ar', 'parent_tmdb_id': '4', 'season_number': '1'});
    expect(sent.headers['Api-Key'], 'k');
    final refused = SubtitlesClient('k', client: MockClient((_) async => http.Response('', 401)));
    expect(refused.find(language: 'ar', name: 'X'), throwsA(isA<SubtitlesException>()));
  });

  test('channel names lose country marks only when asked to', () {
    const list = [Channel(id: '1', name: 'IT: News FHD', categoryId: '1'), Channel(id: '2', name: 'IT: News HD', categoryId: '1')];
    expect(groupChannels(list, const []).single.name, 'News');
    expect(groupChannels(list, const [], clean: false).single.name, 'IT: News FHD');
    expect(groupChannels(list, const [], merge: false).length, 2);
  });
}
