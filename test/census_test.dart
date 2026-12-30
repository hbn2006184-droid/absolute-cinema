import 'dart:convert';
import 'dart:io';

import 'package:absolute_cinema/data/account_client.dart';
import 'package:absolute_cinema/data/identity.dart';
import 'package:absolute_cinema/data/letterboxd_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/census.dart';
import 'package:absolute_cinema/state/street.dart';
import 'package:absolute_cinema/sync/visit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;

Title _film(String raw, String name, int? year, {String category = '1'}) =>
    Title(kind: TitleKind.movie, id: raw, key: 'movie/$name/${year ?? ''}', name: name, rawName: raw, year: year, categoryId: category);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState app(void Function() asked, {AccountClient? accounts}) {
    final reply = MockClient((r) async {
      asked();
      if (r.url.path.endsWith('/search/movie') && '${r.url.queryParameters['query']}'.toLowerCase().startsWith('heat')) {
        return http.Response('{"results":[{"id":949,"title":"Heat","original_title":"Heat","original_language":"en","release_date":"1995-12-15","vote_count":7000,"poster_path":"/h.jpg"}]}', 200);
      }
      return http.Response('{"results":[]}', 200);
    });
    final store = Store.memory();
    final s = AppState(store, accounts: accounts)
      ..client = XtreamClient(parseLogin('secret-host.invalid', 'secret-user', 'secret-pass'), client: MockClient((_) async => http.Response('{}', 200)))
      ..tmdb = TmdbClient('0' * 32, store, client: reply);
    s.apply(const [], {
      TitleKind.movie: [_film('EN| Heat (1995)', 'Heat', 1995), _film('Qwpz (2001)', 'Qwpz', 2001)],
      TitleKind.series: const [],
    }, const {TitleKind.movie: [Category('1', 'أكشن')]});
    return s;
  }

  test('counts, keeps what it found, and does not ask again', () async {
    var asked = 0;
    final s = app(() => asked++), db = sqlite3.openInMemory();
    final c = Census(s, db: db);
    await c.start();
    expect((c.done(TitleKind.movie), c.known(TitleKind.movie), c.unknown.length), (2, 1, 1));
    expect(c.running, isFalse);
    final before = asked;
    await c.start();
    expect(asked, before);
    final again = Census(s, db: db);
    await again.open();
    expect(again.known(TitleKind.movie), 1);
    again.mark(again.counted.firstWhere((x) => x.known.sure), true);
    final text = again.report();
    expect(text, contains('WRONG 1'));
    expect(text, contains('Qwpz (2001) | أكشن'));
    expect(text, isNot(contains('secret')));
  });

  test('waits while something plays', () async {
    final s = app(() {});
    final c = Census(s, db: sqlite3.openInMemory());
    Census.players = 1;
    addTearDown(() => Census.players = 0);
    final work = c.start();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(c.counted, isEmpty);
    c.stop();
    await work;
    expect(c.running, isFalse);
  });

  test('a language in a category narrows the choice', () {
    expect(hintOf('Kara Para', 'مسلسلات تركية مترجمة').from, {'tr'});
    expect(hintOf('x', 'افلام اجنبي مترجم'), (from: const <String>{}, foreign: true));
    expect(hintOf('x', 'مسلسلات تركي وكوري').from, isEmpty);
  });

  test('what lists add to a name is taken off', () {
    (String, int?) read(String raw) {
      final t = tidied(Title(kind: TitleKind.series, id: '1', key: 'k', name: raw, rawName: raw, year: 2026));
      return (Recogniser.namesOf(t).first, t.year);
    }

    expect(read('Ted Lasso (2020-2026)'), ('ted lasso', 2020));
    expect(read('The Last of Us (2023-)'), ('last of us', 2023));
    expect(read('Recep Ivedik 1 2008 (2014)'), ('recep ivedik 1', 2008));
    expect(read('Bridgerton (Telugu)').$1, 'bridgerton');
    expect(read('Haq 2025 [Hindi PreDVD]'), ('haq', 2025));
    expect(read('War Machine 2026 [Tam + Tel + Hin + Eng]'), ('war machine', 2026));
    expect(read('Walk.the.Line.EXTENDED.2005.720p.BrRip.x264.YIFY'), ('walk line', 2005));
    expect(read('Unhinged.1080p.ZEE5.WEB-DL.HIN-ENG').$1, 'unhinged');
    expect(read('2022 Plan A Plan B - 2022'), ('plan plan b', 2022));
    expect(read('6 حامض حلو').$1, 'حامض حلو');
    expect(yearOfList('ENGLISH 2024 - AR SUB'), 2024);
    expect(yearOfList('ENGLISH 2000-2014 - AR SUB'), isNull);
    expect(read('خان الحرير ج1 (1996)'), ('خان الحرير', 1996));
  });

  test('a film is found by its number, whatever the list calls it, until the server says no', () async {
    final s = app(() {});
    const wanted = Title(kind: TitleKind.movie, id: 'tmdb-949', key: 'movie/x/1995', name: 'Fuego contra fuego', year: 1995, tmdbId: 949, available: false);
    expect(s.inSource(wanted).available, isFalse);
    final c = Census(s, db: sqlite3.openInMemory());
    await c.start();
    expect(c.titleOf(wanted)?.rawName, 'EN| Heat (1995)');
    // An exported list gives only a name and a year.
    expect(c.titleOf(const Title(kind: TitleKind.movie, id: 'l', key: 'k', name: 'Heat', year: 1995, available: false))?.rawName, 'EN| Heat (1995)');
    expect(c.titleOf(const Title(kind: TitleKind.movie, id: 'l', key: 'k', name: 'Heat', year: 1986, available: false)), isNull);
    expect(c.titleOf(const Title(kind: TitleKind.series, id: 'l', key: 'k', name: 'x', tmdbId: 949, available: false)), isNull);
    final mine = s.movies.titles.first;
    expect(c.idOf(mine), 949);
    c.tell('[{"enabled":false}]');
    expect((c.idOf(mine), c.titleOf(wanted)), (null, null));
    c.tell('{"message":"not a list"}');
    expect(c.on, isFalse);
    expect(Census(s, db: sqlite3.openInMemory()).on, isFalse);
    c.tell('[{"enabled":true}]');
    expect(c.idOf(mine), 949);
    // Said to be wrong by hand: no page uses it.
    c.mark(c.counted.firstWhere((x) => x.known.sure), true);
    expect((c.idOf(mine), c.titleOf(wanted)), (null, null));
  });

  test('the pages ask the same keeper', () async {
    final s = app(() {});
    await s.census.openWith(sqlite3.openInMemory());
    await s.census.start();
    const wanted = Title(kind: TitleKind.movie, id: 'tmdb-949', key: 'movie/x/1995', name: 'Fuego contra fuego', year: 1995, tmdbId: 949, available: false);
    expect(s.inSource(wanted).rawName, 'EN| Heat (1995)');
    // A friend whose list calls it something else entirely.
    final visit = Visit(s, const Viewer(id: 'x', name: 'x', avatar: 'fox'));
    final t = await visit.find(const ShowAbout(kind: TitleKind.movie, key: 'movie/حراره/1995', name: 'حرارة', copy: 'حرارة 1995 مترجم', year: 1995, tmdbId: 949, seconds: 10200));
    expect(t?.rawName, 'EN| Heat (1995)');
  });

  test('the file is kept between runs, and read away from the pictures', () async {
    final dir = await Directory.systemTemp.createTemp('census');
    Census.folder = dir.path;
    addTearDown(() async {
      Census.folder = null;
      await dir.delete(recursive: true);
    });
    final s = app(() {});
    final first = Census(s);
    await first.start();
    expect(first.known(TitleKind.movie), 1);
    // The list fetched anew: nothing is lost.
    await first.open();
    expect(first.done(TitleKind.movie), 2);
    first.dispose();
    final again = Census(s);
    await Future.wait([again.open(), again.open()]);
    expect(again.idOf(s.movies.titles.first), 949);
    expect(again.titleOf(const Title(kind: TitleKind.movie, id: 'l', key: 'k', name: 'Heat', year: 1995, available: false)), isNotNull);
    again.dispose();
  });

  test('what the keeper found reaches everyone, and nobody asks TMDB again', () async {
    final server = <int, (int, int)>{};
    var seq = 0;
    AccountClient as(bool keeper) => AccountClient(client: MockClient((r) async {
          final j = jsonDecode(r.body) as Map<String, dynamic>;
          if (r.url.path.endsWith('identity_push')) {
            if (!keeper) return http.Response('{"code":"42501"}', 403);
            for (final x in '${j['items']}'.split(',')) {
              final [h, n] = x.split(':').map(int.parse).toList();
              server[h] = (n, ++seq);
            }
            return http.Response('1', 200);
          }
          // One at a time, as a long list comes in parts.
          final next = server.entries.where((e) => e.value.$2 > (j['after_seq'] as int)).toList()..sort((a, b) => a.value.$2 - b.value.$2);
          final one = next.firstOrNull;
          return http.Response(jsonEncode({'keeper': keeper, 'last': one?.value.$2 ?? j['after_seq'], 'full': next.length > 1, 'items': one == null ? '' : '${one.key}:${one.value.$1}'}), 200);
        }));
    void sign(AppState s) => s.cloud.pose(Session(access: 'x', refresh: 'x', until: DateTime(2100), user: 'u', email: 'e'), [Device(id: '1', name: 'x', platform: 'windows', seen: DateTime(2026))], const {});

    final his = app(() {}, accounts: as(true));
    sign(his);
    final keeper = Census(his, db: sqlite3.openInMemory());
    await keeper.open();
    await keeper.share();
    await keeper.start();
    await keeper.share();
    expect(server.values.map((v) => v.$1).toSet(), {949, 0});
    expect('$server', isNot(contains('Heat')));

    var asked = 0;
    final friend = app(() => asked++, accounts: as(false));
    sign(friend);
    final c = Census(friend, db: sqlite3.openInMemory());
    await c.open();
    await c.share();
    await c.start();
    await c.share();
    expect(asked, 0);
    expect(c.keeper, isFalse);
    expect(c.idOf(friend.movies.titles.first), 949);
    expect((c.done(TitleKind.movie), c.known(TitleKind.movie)), (2, 1));

    // Found wrong by the keeper: gone everywhere.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    keeper.mark(keeper.counted.firstWhere((x) => x.known.sure), true);
    await keeper.share();
    await c.share();
    expect(c.idOf(friend.movies.titles.first), isNull);
  });

  test('a name without a year is shared only with the same picture', () {
    expect(Census.digest('movie/heat/1995', 'a', 'x'), Census.digest('movie/heat/1995', 'b', 'y'));
    expect(Census.digest('movie/heat/', 'a', 'x'), isNot(Census.digest('movie/heat/', 'b', 'x')));
  });

  test('films of an export file get their numbers, once, and their marks follow', () async {
    var asked = 0;
    final s = app(() => asked++);
    // The list writes it another way, a year off.
    s.apply(const [], {TitleKind.movie: [_film('حرارة (1996)', 'حرارة', 1996), _film('Qwpz (2001)', 'Qwpz', 2001)], TitleKind.series: const []}, const {});
    await s.census.openWith(sqlite3.openInMemory());
    s.census.pose([Counted(s.movies.titles.first, '', const Known(949, 'poster', name: 'حرارة', year: 1995))]);
    s.store
      ..saveMember('me', 'me', me: true)
      ..logFilms('me', const [LoggedFilm(name: 'Heat', year: 1995), LoggedFilm(name: 'Zzyzx', year: 2006), LoggedFilm(name: 'Zzyzx Two', year: 2007, wanted: true)]);
    s.letterboxd.reload();
    expect(s.letterboxd.missing(wanted: false), hasLength(2));
    await s.letterboxd.numbered();
    for (var i = 0; i < 40 && s.letterboxd.waiting > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect([for (final t in s.letterboxd.missing(wanted: false)) t.name], ['Zzyzx']);
    expect([for (final t in s.letterboxd.missing(wanted: true)) t.name], ['Zzyzx Two']);
    expect(s.watchedOf(s.movies.titles.first).all, isTrue);
    final before = asked;
    await s.letterboxd.numbered();
    expect(asked, before);
  });
}
