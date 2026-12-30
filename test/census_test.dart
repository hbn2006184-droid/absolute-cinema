import 'package:absolute_cinema/data/identity.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/census.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';

Title _film(String raw, String name, int? year, {String category = '1'}) =>
    Title(kind: TitleKind.movie, id: raw, key: 'movie/$name/${year ?? ''}', name: name, rawName: raw, year: year, categoryId: category);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState app(void Function() asked) {
    final reply = MockClient((r) async {
      asked();
      if (r.url.path.endsWith('/search/movie') && '${r.url.queryParameters['query']}'.toLowerCase().startsWith('heat')) {
        return http.Response('{"results":[{"id":949,"title":"Heat","original_title":"Heat","original_language":"en","release_date":"1995-12-15","vote_count":7000,"poster_path":"/h.jpg"}]}', 200);
      }
      return http.Response('{"results":[]}', 200);
    });
    final store = Store.memory();
    final s = AppState(store)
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
}
