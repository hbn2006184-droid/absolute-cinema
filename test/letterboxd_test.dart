import 'dart:convert';

import 'package:absolute_cinema/data/letterboxd_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/letterboxd.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _feed = '''<?xml version='1.0' encoding='utf-8'?><rss version="2.0"><channel><title>Letterboxd - Sam</title>
<item><title>Red Sand, 2025 - ★★★★½</title><link>https://letterboxd.com/sam/film/red-sand/</link><guid isPermaLink="false">letterboxd-watch-1</guid>
<letterboxd:watchedDate>2026-12-20</letterboxd:watchedDate><letterboxd:rewatch>No</letterboxd:rewatch><letterboxd:filmTitle>Red Sand</letterboxd:filmTitle><letterboxd:filmYear>2025</letterboxd:filmYear><letterboxd:memberRating>4.5</letterboxd:memberRating><letterboxd:memberLike>No</letterboxd:memberLike><tmdb:movieId>77</tmdb:movieId><description><![CDATA[ <p><img src="https://a.example/p.jpg"/></p> <p>Watched on Sunday</p> ]]></description><dc:creator>Sam &amp; Co</dc:creator></item>
<item><title>Lock &amp; Key, 2019</title><letterboxd:watchedDate>2026-12-01</letterboxd:watchedDate><letterboxd:filmTitle>Lock &amp; Key&#039;s</letterboxd:filmTitle><letterboxd:filmYear>2019</letterboxd:filmYear><tmdb:movieId>78</tmdb:movieId><description><![CDATA[ x ]]></description><dc:creator>Sam &amp; Co</dc:creator></item>
<item><title>A list</title><guid isPermaLink="false">letterboxd-list-2</guid><description><![CDATA[ <ol></ol> ]]></description><dc:creator>Sam &amp; Co</dc:creator></item>
</channel></rss>''';

const _red = Title(kind: TitleKind.movie, id: 'm1', key: 'movie/red sand/2025', name: 'Red Sand', year: 2025, categoryId: '1');
const _blue = Title(kind: TitleKind.movie, id: 'm2', key: 'movie/blue door/2020', name: 'Blue Door', year: 2020, categoryId: '1');

AppState _state() => AppState(Store.memory())
  ..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'), client: MockClient((_) async => http.Response('', 500)))
  ..apply(const [], const {TitleKind.movie: [_red, _blue], TitleKind.series: []},
      const {TitleKind.movie: [Category('1', 'x')], TitleKind.series: []});

Letterboxd _boxd(AppState s, {int status = 200}) => Letterboxd(s,
    client: LetterboxdClient(client: MockClient((_) async => http.Response.bytes(utf8.encode(_feed), status))));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads a feed and leaves lists out', () {
    final list = LetterboxdClient.parseFeed(_feed);
    expect(list.map((f) => (f.name, f.year, f.tmdbId, f.rating)), [('Red Sand', 2025, 77, 4.5), ("Lock & Key's", 2019, 78, null)]);
    expect((list.first.poster, list.first.at), ('https://a.example/p.jpg', DateTime(2026, 12, 20)));
  });

  test('takes a name or a pasted address', () {
    expect(LetterboxdClient.memberIn(' https://letterboxd.com/Sam_1/films/ '), 'sam_1');
    expect(LetterboxdClient.memberIn('@sam'), 'sam');
    expect(LetterboxdClient.memberIn('../x'), isNull);
    expect(LetterboxdClient.memberIn('سام'), isNull);
  });

  test("the viewer's own films are marked once, and an undone mark stays undone", () async {
    final s = _state();
    final lb = _boxd(s);
    expect(await lb.add('sam', me: true), isNull);
    expect(lb.me!.shown, 'Sam & Co');
    expect(s.watchedOf(_red).all, isTrue);
    expect(s.watchedOf(_blue).all, isFalse);
    await s.setSeen(_red, false);
    await lb.refresh();
    expect(s.watchedOf(_red).all, isFalse);
  });

  test('a friend shows up beside the film without marking it', () async {
    final s = _state();
    final lb = _boxd(s);
    await lb.add('sam', me: false);
    expect(s.watchedOf(_red).all, isFalse);
    expect(lb.about(_red, const Details()).single.$2.rating, 4.5);
    // An Arabic name in the source still matches, by number or by the original name.
    const arabic = Title(kind: TitleKind.movie, id: 'm3', key: 'k', name: 'رمل أحمر', year: 2025);
    expect(lb.about(arabic, const Details()), isEmpty);
    expect(lb.about(arabic, const Details(tmdbId: 77)).length, 1);
    expect(lb.about(arabic, const Details(originalName: 'Red Sand')).length, 1);
    expect(lb.recent(onlyMine: true).map((e) => e.$1.id), ['m1']);
    expect(lb.recent(onlyMine: false).length, 2);
    lb.remove(lb.friends.single);
    expect(lb.about(_red, const Details()), isEmpty);
  });

  test('says why a member could not be added', () async {
    final s = _state();
    expect(await _boxd(s, status: 404).add('sam', me: true), LetterboxdProblem.noMember.message);
    expect(await _boxd(s, status: 500).add('sam', me: true), LetterboxdProblem.unreachable.message);
    expect(await _boxd(s).add('اسم', me: true), isNotNull);
    expect(s.store.members(), isEmpty);
  });

  test('takes in the whole export', () async {
    final s = _state();
    final lb = _boxd(s);
    await lb.add('sam', me: true);
    final zip = Archive();
    void put(String name, String text) {
      final b = utf8.encode(text);
      zip.addFile(ArchiveFile(name, b.length, b));
    }

    put('watched.csv', 'Date,Name,Year,Letterboxd URI\n2020-01-02,"Door, The ""Big""",2018,u\n2021-05-05,Red Sand,2025,u\n');
    put('ratings.csv', 'Date,Name,Year,Letterboxd URI,Rating\n2020-01-02,"Door, The ""Big""",2018,u,3.5\n');
    put('watchlist.csv', 'Date,Name,Year,Letterboxd URI\n2022-01-01,Blue Door,2020,u\n');
    put('deleted/diary.csv', 'Date,Name,Year\n2022-01-01,Gone,2000\n');
    final (all, here) = lb.take(ZipEncoder().encode(zip), 'export.zip');
    expect((all, here), (3, 2));
    expect(s.inMyList(_blue), isTrue);
    expect(s.watchedOf(_blue).all, isFalse);
    final mine = s.store.loggedFilms('sam');
    expect(mine.where((f) => f.name.startsWith('Door')).single.rating, 3.5);
    // The feed's rating and number survive the file, which has neither for this film.
    expect(mine.where((f) => f.name == 'Red Sand').map((f) => (f.rating, f.tmdbId)), [(4.5, 77)]);
    expect(() => lb.take(utf8.encode('hello'), 'x.csv'), throwsA(isA<LetterboxdException>()));
  });
}
