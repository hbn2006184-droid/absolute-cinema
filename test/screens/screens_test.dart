// Draws the main screens with invented titles, so the design can be looked at without a source.
// flutter test --update-goldens test/screens
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:absolute_cinema/core/theme.dart';
import 'package:absolute_cinema/data/account_client.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/letterboxd_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/ui/account_page.dart';
import 'package:absolute_cinema/ui/first_run.dart';
import 'package:absolute_cinema/ui/live_page.dart';
import 'package:absolute_cinema/ui/phone.dart';
import 'package:absolute_cinema/data/matches_client.dart';
import 'package:absolute_cinema/state/matches.dart';
import 'package:absolute_cinema/state/suggest.dart';
import 'package:absolute_cinema/ui/league_page.dart';
import 'package:absolute_cinema/ui/match_bits.dart';
import 'package:absolute_cinema/ui/match_page.dart';
import 'package:absolute_cinema/ui/pick_page.dart';
import 'package:absolute_cinema/ui/ticket.dart';
import 'package:absolute_cinema/ui/player_host.dart';
import 'package:absolute_cinema/ui/player_panels.dart';
import 'package:absolute_cinema/ui/link_page.dart';
import 'package:absolute_cinema/ui/login_page.dart';
import 'package:absolute_cinema/state/account.dart';
import 'package:absolute_cinema/state/bells.dart';
import 'package:absolute_cinema/state/street.dart';
import 'package:absolute_cinema/state/tips.dart';
import 'package:absolute_cinema/ui/tips.dart';
import 'package:absolute_cinema/sync/visit.dart';
import 'package:absolute_cinema/ui/hall.dart';
import 'package:absolute_cinema/ui/logo.dart';
import 'package:absolute_cinema/ui/street_page.dart';
import 'package:absolute_cinema/ui/person_page.dart';
import 'package:absolute_cinema/ui/search_page.dart';
import 'package:absolute_cinema/data/identity.dart';
import 'package:absolute_cinema/state/census.dart';
import 'package:absolute_cinema/ui/census_page.dart';
import 'package:absolute_cinema/ui/missing_page.dart';
import 'package:absolute_cinema/ui/settings_page.dart';
import 'package:absolute_cinema/ui/vod_player_page.dart';
import 'package:absolute_cinema/ui/shell.dart';
import 'package:absolute_cinema/ui/title_page.dart';
import 'package:absolute_cinema/ui/vod_chrome.dart';
import 'package:absolute_cinema/ui/widgets.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// Hills under a sun, different for each address.
class _Scene extends CustomPainter {
  _Scene(this.seed);
  final String seed;
  @override
  void paint(Canvas c, Size s) {
    final r = Random(seed.codeUnits.fold<int>(3, (a, b) => (a * 31 + b) & 0xFFFFFF));
    final hue = r.nextDouble() * 360;
    Color tone(double l, [double shift = 0]) => HSLColor.fromAHSL(1, (hue + shift) % 360, .42, l).toColor();
    c.drawRect(Offset.zero & s, Paint()..color = tone(.3));
    c.drawCircle(Offset(s.width * (.2 + r.nextDouble() * .6), s.height * .32), s.shortestSide * .17, Paint()..color = tone(.76, 40));
    for (var i = 0; i < 3; i++) {
      final y = s.height * (.5 + i * .15);
      final path = Path()..moveTo(0, y);
      path.cubicTo(s.width * .3, y - s.height * .16 * r.nextDouble(), s.width * .6, y + s.height * .1, s.width, y - s.height * .08 * r.nextDouble());
      path
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      c.drawPath(path, Paint()..color = tone(.22 - i * .06, -10));
    }
  }

  @override
  bool shouldRepaint(_Scene old) => false;
}

const _names = ['آخر قطار للبصرة', 'حارس المنارة', 'تحت الصفر', 'سوق الليل', 'بيت الجيران', 'الطابق الأخير', 'رمل أحمر', 'صوت البحر', 'مفتاح قديم', 'ساعة الصفر', 'ظل النخيل', 'جسر الأئمة', 'رسالة من الموصل', 'مطر تموز'];
const _genres = ['Drama', 'Action', 'Horror', 'Comedy', 'Crime'];

class _SampleState extends AppState {
  _SampleState(super.store);
  @override
  Future<Details> details(Title t) => SynchronousDetails(Details(
        clips: const [ClipInfo('a', 'التريلر الرسمي', 'تريلر'), ClipInfo('b', 'مشهد المحطة', 'مشهد')], language: 'العربية', released: '14/3/2025', status: 'نازل', director: 'مخرج تجريبي',
        plot: 'سائق قطار برحلته الأخيرة، وراكب ما موجود اسمه بالقائمة. كل محطة تكشف جزء من الحقيقة، والطريق يصير أطول كل ما قربوا من النهاية.',
        genres: const ['دراما', 'إثارة'], crew: const [Person('مخرج تجريبي', role: 'المخرج', photo: 'face0', id: 99)], minutes: 108, year: 2025, rating: 7.8, age: 'PG-13', trailer: 'abcdefghijk',
        backdrop: 'wide-${t.name}', poster: t.poster,
        cast: [for (var i = 1; i < 11; i++) Person('ممثل $i', role: 'شخصية $i', id: i, photo: i % 4 == 3 ? '' : 'face$i')],
        episodes: t.kind == TitleKind.movie ? const [] : [
          for (var s = 1; s < 4; s++)
            for (var e = 1; e < 9; e++) Episode(id: '$s-$e', season: s, number: e, title: 'عنوان الحلقة', image: 'ep$s$e', seconds: 2700, plot: 'أحداث الحلقة باختصار'),
        ],
      ));

  @override
  Future<int?> personId(Person p) => SynchronousFuture(p.id);

  @override
  Future<PersonInfo?> person(int id) => _Named(PersonInfo(
        id: id, name: 'مخرج تجريبي', photo: 'face0', born: DateTime(1970, 3, 2), place: 'بغداد، العراق',
        about: 'بدأ بأفلام قصيرة، وبعدها صار يخرج أفلام طويلة ومسلسلات. اشتغل ويا فريق ثابت من أول فلم، ومعروف بالمشاهد الليلية والقصص اللي تصير بمكان واحد.',
        works: [
          for (final (i, t) in [...movies.titles.skip(4).take(6), ...series.titles.skip(2).take(3)].indexed)
            Work(t, directed: true, acted: i.isEven),
          for (var i = 0; i < 9; i++)
            Work(Title(kind: TitleKind.movie, id: 'tmdb-$i', key: 'x/$i', name: 'عمل قديم ${i + 1}', poster: 'old$i', year: 1999 + i, available: false), directed: true),
        ],
      ));
}

/// A page of its own for people, so none of them is a real one.
class _Named extends SynchronousFuture<PersonInfo?> {
  _Named(super.value);
}

/// Completes in the same frame, so a picture needs no waiting.
class SynchronousDetails extends SynchronousFuture<Details> {
  SynchronousDetails(super.value);
}

const _ali = Viewer(id: 'ali-3', name: 'علي', avatar: 'fox'), _zain = Viewer(id: 'zain', name: 'زين', avatar: 'rabbit');

/// Friends on the street, two of them with a film on.
void neighbours(AppState s) {
  Street.posed = true;
  // ignore: invalid_use_of_visible_for_testing_member
  s.cloud.pose(Session(access: '', refresh: '', until: DateTime(2100), user: 'me', email: 'me@test.invalid'),
      [Device(id: '1', name: 'x', platform: 'windows', seen: DateTime(2026))], const {});
  Show show(Title t, double pos, double seconds, {int season = 0, int episode = 0}) => Show(
      item: t.key,
      pos: pos,
      at: 0,
      playing: false,
      about: ShowAbout(kind: t.kind, key: t.key, name: t.name, seconds: seconds, season: season, episode: episode));
  s.street
    ..code = 'J3DBUAMH'
    ..friends = [
      Neighbour(id: _ali.id, name: 'علي', avatar: 'fox', show: show(s.movies.titles[1], 2520, 7080)),
      Neighbour(id: _zain.id, name: 'زين', avatar: 'rabbit', show: show(s.series.titles[2], 500, 2700, season: 1, episode: 4), seats: const [Viewer(id: 's', name: 'سارة', avatar: 'bear')]),
      const Neighbour(id: 'karrar', name: 'كرار', avatar: 'wolf', last: 'سوق الليل'),
      const Neighbour(id: 'noor7', name: 'نور', avatar: 'owl'),
    ];
}

/// A film with the row, or the lights, over it.
Widget _hall(bool lights) {
  const who = [_ali, Viewer(id: 'me', name: 'حسين', avatar: 'monkey'), _zain, Viewer(id: 's', name: 'سارة', avatar: 'bear'), Viewer(id: 'o', name: 'نور', avatar: 'owl')];
  return Scaffold(
      body: Builder(
          builder: (c) => Stack(fit: StackFit.expand, children: [
                CustomPaint(painter: _Scene('film')),
                lights ? const HallLights(who: who) : Align(alignment: Alignment.bottomCenter, child: HallRow(who: who, height: MediaQuery.sizeOf(c).height < 500 ? 104 : 170)),
              ])));
}

_SampleState sample() {
  final store = Store.memory();
  final s = _SampleState(store)..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'));
  List<Title> titles(TitleKind k) => [
        for (var i = 0; i < 42; i++)
          () {
            final name = '${_names[(i * 5 + k.index * 3) % _names.length]}${i < 14 ? '' : ' ${i ~/ 14 + 1}'}';
            return Title(kind: k, id: '${k.name}$i', key: titleKey(k, name, 2025), name: name, rawName: '$name FHD مترجم', poster: 'poster-${k.name}$i',
                rating: 6 + (i * 7 % 29) / 10, year: 2025, categoryId: '${i % 4}', added: 1000 - i, genre: _genres[i % 5]);
          }(),
      ];
  final movies = titles(TitleKind.movie), series = titles(TitleKind.series);
  movies.add(Title(kind: TitleKind.movie, id: 'v2', key: movies[0].key, name: movies[0].name, rawName: '${movies[0].name} 4K مدبلج', poster: movies[0].poster, categoryId: '1'));
  const cats = [Category('0', 'أفلام عربية 2026'), Category('1', 'أكشن'), Category('2', 'عائلي'), Category('3', 'كلاسيكيات')];
  final at = DateTime.now().microsecondsSinceEpoch;
  for (final (i, t) in [movies[2], series[1], movies[7], series[4]].indexed) {
    store.saveProgress(s.source, Progress(kind: t.kind, itemId: t.kind == TitleKind.movie ? t.id : '1-${i + 2}', titleKey: t.key, titleId: t.id, season: 1, episode: i + 2, position: 1500 + i * 900, duration: 6500, done: false, at: at - i));
  }
  for (final t in [series[8], movies[9]]) {
    store.setInMyList(s.source, t.key, true);
  }
  store
    ..saveMember('sample_me', 'حسابي', me: true)
    ..saveMember('sample_a', 'صديق أول', me: false)
    ..saveMember('sample_b', 'صديق ثاني', me: false)
    ..logFilms('sample_me', [LoggedFilm(name: movies[0].name, year: 2025, rating: 4.5)])
    ..logFilms('sample_a', [for (final i in [0, 5, 8, 11]) LoggedFilm(name: movies[i].name, year: 2025, rating: 3 + i % 4 / 2, at: DateTime(2026, 12, 20 - i))])
    ..logFilms('sample_b', [for (final i in [0, 8, 13]) LoggedFilm(name: movies[i].name, year: 2025, rating: i == 13 ? null : 5, at: DateTime(2026, 12, 19 - i))]);
  final channels = [
    for (final (i, n) in ['رياضة 1', 'أخبار 1', 'سينما 1', 'أطفال 1', 'وثائقي 1', 'رياضة 2', 'أخبار 2', 'سينما 2', 'موسيقى', 'طبخ', 'منوعات', 'رياضة 3'].indexed)
      for (final q in ['FHD', 'HD']) Channel(id: '$i$q', name: '$n $q', categoryId: '${i % 3}', added: i),
  ];
  const live = [Category('0', 'رياضة'), Category('1', 'أخبار'), Category('2', 'ترفيه')];
  final groups = groupChannels(channels, live);
  for (final g in groups.take(3)) {
    store.setFavorite(s.source, g.key, true);
  }
  store.addRecent(s.source, groups[4].key);
  store.addSeen(s.source, movies[4].key, 0, 0);
  store.addSeen(s.source, movies[12].key, 0, 0);
  for (final (i, t) in [series[1], series[6], series[7]].indexed) {
    store.setEpisodeCount(s.source, t.key, 24);
    for (var e = 0; e < (i == 2 ? 24 : 5); e++) {
      store.addSeen(s.source, t.key, 1 + e ~/ 8, 1 + e % 8);
    }
  }
  for (final (i, m) in [35, 80, 0, 20, 55, 120, 95].indexed) {
    store.logWatching(s.source, 'movie', i.isEven ? 'دراما' : 'أكشن', m * 60, DateTime.now().subtract(Duration(days: i)));
  }
  s
    ..setProfile('HBN', 'monkey')
    ..categories = live
    ..ready = true
    ..account = AccountInfo(expires: DateTime.now().add(const Duration(days: 24)), maxConnections: 1, activeConnections: 1)
    ..allCategories = const {'live': live, 'movie': cats, 'series': cats}
    ..apply(groups, {TitleKind.movie: movies, TitleKind.series: series}, const {TitleKind.movie: cats, TitleKind.series: cats});
  s.movies.trending = movies.skip(3).take(12).toList();
  s.series.trending = [...series.skip(5).take(10)];
  s.recommended = movies.reversed.take(12).toList();
  return s;
}

Future<void> shoot(WidgetTester tester, String name, Widget page, {double height = 900, double width = 1440, Finder? over, void Function(AppState)? before, FakeViewPadding? pad, bool dense = false}) async {
  const dots = 1.0;
  debugDisableShadows = false;
  tester.view.devicePixelRatio = dots;
  tester.view.physicalSize = Size(width * dots, height * dots);
  if (pad != null) tester.view.padding = FakeViewPadding(left: pad.left * dots, top: pad.top * dots, right: pad.right * dots, bottom: pad.bottom * dots);
  addTearDown(tester.view.reset);
  final s = sample();
  before?.call(s);
  await tester.pumpWidget(AppScope(
    state: s,
    child: RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: page,
      ),
    ),
  ));
  // Pictures that come with the app need real time to load.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate().toList()) {
      final i = (e.widget as Image).image;
      if (i is AssetImage) await precacheImage(i, e);
    }
  });
  await tester.pump(const Duration(milliseconds: 700));
  if (over != null) {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await tester.ensureVisible(over);
    await tester.pump(const Duration(milliseconds: 100));
    await mouse.moveTo(tester.getCenter(over));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
  }
  await tester.pump(const Duration(milliseconds: 700));
  final broken = tester.takeException();
  if (dense) {
    // Sharp enough to be looked at on a real phone.
    final page = tester.renderObject<RenderRepaintBoundary>(find.ancestor(of: find.byType(MaterialApp), matching: find.byType(RepaintBoundary)).first);
    final picture = await tester.runAsync(() => page.toImage(pixelRatio: 3));
    await expectLater(picture, matchesGoldenFile('images/$name.png'));
  } else {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('images/$name.png'));
  }
  debugDisableShadows = true;
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  expect(broken, isNull, reason: name);
}

/// The same page as an iPhone shows it, with the room its clock and home line take.
Future<void> phone(WidgetTester tester, String name, Widget page, {double? height, bool lying = false, void Function(AppState)? before}) async {
  Phone.pretend = true;
  addTearDown(() => Phone.pretend = false);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPadding);
  await shoot(tester, 'phone_$name', MediaQuery.withClampedTextScaling(child: page), pad: lying ? const FakeViewPadding(left: 47, right: 47, bottom: 21) : const FakeViewPadding(top: 47, bottom: 34),
      width: lying ? 844 : 390, height: height ?? (lying ? 390 : 844), dense: true, before: before);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Matches.still = true;
    await (FontLoader('Alexandria')..addFont(rootBundle.load('assets/fonts/Alexandria.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    Art.testPicture = (url, fit) => CustomPaint(painter: _Scene(url), size: Size.infinite);
  });

  testWidgets('opening, half way', (t) => shoot(t, 'intro', const Intro(ready: false, play: true, child: SizedBox())));
  testWidgets('first subscription', (t) => shoot(t, 'login', const LoginPage()));
  for (final step in AccountStep.values) {
    testWidgets('account, ${step.name}', (t) => shoot(t, 'account_${step.name}', AccountPage(step: step, email: 'name@example.com')));
  }
  testWidgets('first download', (t) => shoot(t, 'preparing', const Shell(), before: (s) {
        s
          ..firstLoad = true
          ..refreshing = true
          ..partsDone = 1;
      }));
  testWidgets('home', (t) => shoot(t, 'home', const Shell()));
  testWidgets('poster under the mouse', (t) => shoot(t, 'pop', const Shell(start: Section.movies), over: find.byType(PosterCard).at(2)));
  testWidgets('person', (t) => shoot(t, 'person', const PersonPage(person: Person('مخرج تجريبي', id: 99)), height: 1300));
  for (final tab in SettingsTab.values) {
    testWidgets('settings, ${tab.name}', (t) => shoot(t, 'settings_${tab.name}', Shell(start: Section.settings, settings: tab), height: 1250));
  }
  testWidgets('settings, signed in', (t) => shoot(t, 'settings_signed_in', const Shell(start: Section.settings), height: 1250, before: (s) => s.cloud.pose(
      Session(access: '', refresh: '', until: DateTime(2100), user: 'x', email: 'name@example.com'),
      [Device(id: '1', name: 'HBN-PC', platform: 'windows', seen: DateTime.now()), Device(id: '2', name: 'iPhone', platform: 'ios', seen: DateTime.now().subtract(const Duration(hours: 3)))],
      {s.source})));
  testWidgets('home, whole page', (t) => shoot(t, 'home_long', const Shell(), height: 5200));
  testWidgets('movies', (t) => shoot(t, 'movies', const Shell(start: Section.movies)));
  testWidgets('expiry notice', (t) => shoot(t, 'expiry', const Shell(start: Section.series), before: (s) => s.account = AccountInfo(expires: DateTime.now().add(const Duration(days: 3)))));
  testWidgets('the street', (t) => shoot(t, 'street', const Shell(start: Section.street), before: neighbours));
  testWidgets('the street, narrow', (t) => shoot(t, 'street_narrow', const Shell(start: Section.street), width: 1024, height: 700, before: neighbours));
  testWidgets('the street, empty', (t) => shoot(t, 'street_empty', const Shell(start: Section.street), before: (s) {
        neighbours(s);
        s.street.friends = const [];
      }));
  void told(AppState s) {
    neighbours(s);
    Tip tip(String id, Title t, Viewer from, String words, {bool seen = false, bool mine = true}) => Tip(
        id: id, from: from, words: words, seen: seen, poster: 'https://image.tmdb.org/t/p/w342/x.jpg',
        about: ShowAbout(kind: t.kind, key: mine ? t.key : 'movie/other/1999', name: mine ? t.name : 'فلم مو عندك', year: 2025));
    s.tips
      ..list = [
        tip('1', s.movies.titles[5], _ali, 'لا تفوتك النهاية، شوفه بالليل وحدك وعلي الصوت'),
        tip('2', s.series.titles[3], _zain, ''),
        tip('3', s.movies.titles[8], _ali, 'خرافي', seen: true),
        tip('4', s.movies.titles[9], _zain, 'أحسن فلم شفته هالسنة', mine: false),
      ]
      ..answers = const [TipAnswer(id: 'a', who: _ali, name: 'سوق الليل', stars: 4)];
  }
  testWidgets('home with tips', (t) => shoot(t, 'home_tips', const Shell(), height: 1700, before: told));
  testWidgets('phone, home with tips', (t) => phone(t, 'home_tips', const Shell(), height: 1300, before: told));
  Widget tipDialog() => TipDialog(title: sample().movies.titles[3], poster: 'x');
  testWidgets('telling a friend', (t) => shoot(t, 'tip', tipDialog(), before: neighbours));
  testWidgets('phone, telling a friend', (t) => phone(t, 'tip', tipDialog(), before: neighbours));
  testWidgets('friends', (t) => shoot(t, 'friends', const FriendsDialog(), before: neighbours));
  testWidgets('the door of a hall', (t) => shoot(t, 'hall_door', const HallDoorPage(host: _ali, posed: (VisitStep.place, null)), before: neighbours));
  testWidgets('a hall without the film', (t) => shoot(t, 'hall_missing', const HallDoorPage(host: _zain, posed: (VisitStep.film, '"رمل أحمر" مو موجود باشتراكك')), before: neighbours));
  final maybe = [
    for (final (i, raw, year) in const [(1, 'TR| Esref Tek (2026)', 2026), (2, 'مسلسل اشرف تيك مدبلج', null), (3, 'حلم أشرف', 2025)])
      Title(kind: TitleKind.series, id: '$i', key: 'series/$i/', name: raw, rawName: raw, year: year, categoryId: ''),
  ];
  testWidgets('choosing the film at the door', (t) => shoot(t, 'hall_choose', HallDoorPage(host: _zain, maybe: maybe, posed: const (VisitStep.film, 'ما تأكدنا يا واحد هو "أشرف تك" عندك، اختاره')), before: neighbours));
  testWidgets('phone, choosing the film at the door', (t) => phone(t, 'hall_choose', HallDoorPage(host: _zain, maybe: maybe, posed: const (VisitStep.film, 'ما تأكدنا يا واحد هو "أشرف تك" عندك، اختاره')), before: neighbours));
  void counted(AppState s) => s.census.pose([
        for (final (i, t) in [...s.movies.titles.take(24), ...s.series.titles.take(16)].indexed)
          Counted(t, 'أكشن', i % 9 == 4 ? const Known(null, 'unsure') : Known(i, 'name', name: t.name, year: 2025, poster: '/p$i'), wrong: i == 5),
      ], on: true);
  testWidgets('how many are recognised', (t) => shoot(t, 'census', const CensusPage(), height: 1100, before: counted));
  testWidgets('the first row', (t) => shoot(t, 'hall_row', _hall(false), height: 810));
  testWidgets('films the subscription does not have', (t) => shoot(t, 'missing', const MissingPage(), before: (s) {
        s.store.logFilms('sample_me', [for (var i = 0; i < 17; i++) LoggedFilm(name: 'فلم قديم ${i + 1}', year: 1990 + i, tmdbId: 9000 + i, poster: 'old$i', wanted: i > 12)]);
        s.letterboxd.reload();
      }));
  testWidgets('someone came in', (t) => shoot(t, 'hall_arrival', Scaffold(body: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _Scene('film')),
        const PositionedDirectional(top: 24, end: 28, child: ArrivalLine('علي وزين دخلوا')),
      ])), height: 810));
  testWidgets('the lights', (t) => shoot(t, 'hall_lights', _hall(true), height: 810));
  testWidgets('phone, the street', (t) => phone(t, 'street', const Shell(start: Section.street), before: neighbours));
  testWidgets('phone, the street, empty', (t) => phone(t, 'street_empty', const Shell(start: Section.street), before: (s) {
        neighbours(s);
        s.street.friends = const [];
      }));
  testWidgets('phone, friends', (t) => phone(t, 'friends', const FriendsDialog(), before: neighbours));
  testWidgets('phone, the door of a hall', (t) => phone(t, 'hall_door', const HallDoorPage(host: _ali, posed: (VisitStep.place, null)), before: neighbours));
  testWidgets('phone, the first row', (t) => phone(t, 'hall_row', _hall(false), lying: true));
  testWidgets('phone, the lights', (t) => phone(t, 'hall_lights', _hall(true), lying: true));
  testWidgets('update notice', (t) => shoot(t, 'update', const Shell(start: Section.series), before: (s) => s.updates
    ..ready = '0.7.0'
    ..notes = File('installer/notes.txt').readAsStringSync().trim()));
  testWidgets('phone, what is new', (t) => phone(t, 'news', const Shell(), before: (s) => s.news = File('installer/notes.txt').readAsStringSync().trim()));
  testWidgets('phone, update', (t) => phone(t, 'update', const Shell(), before: (s) => s.updates
    ..ready = '0.7.0'
    ..notes = File('installer/notes.txt').readAsStringSync().trim()));
  testWidgets('what is new', (t) => shoot(t, 'news', const Shell(), before: (s) => s.news = File('installer/notes.txt').readAsStringSync().trim()));
  testWidgets('live', (t) => shoot(t, 'live', const Shell(start: Section.live)));
  for (final q in ['', 'سوق', 'رياضة']) {
    testWidgets('search for "$q"', (t) => shoot(t, 'search_${q.length}', Stack(children: [
          const Shell(),
          const Positioned.fill(child: ColoredBox(color: Color(0xB3000000))),
          SearchPanel(start: q),
        ])));
  }
  testWidgets('narrow window', (t) => shoot(t, 'narrow', const Shell(), width: 700, height: 900));
  testWidgets('movie page', (t) => shoot(t, 'movie', TitlePage(title: sample().movies.titles.first), height: 1300, before: (s) {
        s
          ..tmdb = TmdbClient('x' * 40, s.store)
          ..store.setImdbNumber(s.movies.titles.first.key, 7);
        s.imdb.pose(Int64List.fromList([7 << 32 | 12000 << 8 | 73]), s.store.imdbNumbers());
      }));
  testWidgets('series page', (t) => shoot(t, 'series', TitlePage(title: sample().series.titles[1]), height: 1500));
  List<Suggestion> board() => [
        for (final (i, why) in const ['يشبه "حارس المنارة"', 'جماعتك بـ Letterboxd قيّموه عالي', 'من أعلى تقييمات أكشن'].indexed)
          Suggestion(sample().movies.titles[i + 3], rating: 7.8 + i * .3, votes: 96000 + i * 118000, why: why),
      ];
  void asked(AppState s) => s.suggest.ask(kind: TitleKind.movie, taste: tastes[1], span: spansOf(TitleKind.movie)[2]);
  testWidgets('what to watch', (t) => shoot(t, 'pick', PickPage(posed: board()), height: 960, before: asked));
  testWidgets('what to watch, a word open', (t) => shoot(t, 'pick_open', PickPage(posed: board(), open: 1), height: 1100, before: asked));
  testWidgets('what to watch, nothing', (t) => shoot(t, 'pick_none', const PickPage(posed: []), before: asked));
  testWidgets('what to watch, narrowed', (t) => shoot(t, 'pick_narrow', PickPage(posed: board(), open: 5), height: 1100, before: (s) {
        asked(s);
        s.suggest.ask(era: eras[2], subject: subjects[2]);
      }));
  testWidgets('quick clicks on a button never reach the picture behind it', (t) async {
    var button = 0, behind = 0;
    await t.pumpWidget(MaterialApp(
        home: Stack(children: [
      Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, onDoubleTap: () => behind++)),
      Center(child: BarIcon.soft(Icons.forward_10_rounded, 'x', () => button++)),
    ])));
    for (var i = 0; i < 6; i++) {
      await t.tap(find.byType(BarIcon));
      await t.pump(const Duration(milliseconds: 90));
    }
    await t.pump(const Duration(seconds: 1));
    expect((button, behind), (6, 0));
  });
  testWidgets('phone, what to watch', (t) => phone(t, 'pick', PickPage(posed: board()), before: asked));
  testWidgets('phone, what to watch, a word open', (t) => phone(t, 'pick_open', PickPage(posed: board(), open: 1), height: 1100, before: asked));
  for (final (name, at) in const [('print', .62), ('ready', 1.0), ('tear', 1.5), ('open', 2.55)]) {
    Widget show() => TicketShow(at: at, curtain: Curtain(), onDone: () {},
        parts: filmTicket(Title(kind: TitleKind.movie, id: '1', key: 'k', name: _names[3], poster: 'ticket'), 112));
    testWidgets('ticket, $name', (t) => shoot(t, 'ticket_$name', show()));
    testWidgets('phone, ticket, $name', (t) => phone(t, 'ticket_$name', show()));
  }
  final night = DateTime(2026, 12, 30, 23, 3);
  void stadium(AppState s) {
    Matches.clock = () => night;
    addTearDown(() => Matches.clock = DateTime.now);
    s.matches
      ..pose(night, _night(night))
      ..poseTable('s24', _table())
      ..poseTable('bnba', _table());
    s.apply(groupChannels([
      for (final n in ['1', '2', '3', '4', '5', '6', 'EN 1'])
        for (final q in ['4K', 'FHD', 'HD']) Channel(id: '$n$q', name: 'AR: beIN SPORTS $n $q', categoryId: 'b'),
      for (final q in ['FHD', 'HD']) Channel(id: 't$q', name: 'Thmanyah 1 $q', categoryId: 'b'),
    ], const [Category('b', 'AR | BEIN SPORTS')]), const {}, const {});
    s.categories = const [Category('b', 'AR | BEIN SPORTS')];
    s.matches.toggle(_club('أرسنال', 'DB0007'));
    s.matches.answered();
  }
  Game game(int i) => _night(night).games[i];
  const story = [
    GameEvent(Happening.goal, minute: '7', home: false, player: 'لاعب أول'), GameEvent(Happening.yellow, minute: '19', home: true, player: 'لاعب ثانٍ'),
    GameEvent(Happening.pen, minute: '24', home: true, player: 'لاعب ثالث'), GameEvent(Happening.goal, minute: '31', home: false, player: 'لاعب رابع'),
  ];
  testWidgets('matches', (t) => shoot(t, 'matches', const Shell(start: Section.matches), height: 1250, before: stadium));
  testWidgets('matches, narrow', (t) => shoot(t, 'matches_narrow', const Shell(start: Section.matches), width: 900, height: 1250, before: stadium));
  testWidgets('match', (t) => shoot(t, 'match', MatchPage(game: game(0), events: story), height: 1150, before: stadium));
  testWidgets('match, a goal', (t) => shoot(t, 'match_goal', MatchPage(game: game(0), events: story, flash: .1), height: 900, before: stadium));
  testWidgets('match, basketball', (t) => shoot(t, 'match_nba', MatchPage(game: game(9), events: const []), before: stadium));
  testWidgets('match, tennis', (t) => shoot(t, 'match_tennis', MatchPage(game: game(8), events: const []), before: stadium));
  testWidgets('league', (t) => shoot(t, 'league', const LeaguePage(id: 's24'), before: stadium));
  testWidgets('teams', (t) => shoot(t, 'teams', const TeamsPage(), before: stadium));
  testWidgets('phone, matches', (t) => phone(t, 'matches', const Shell(start: Section.matches), height: 1500, before: stadium));
  testWidgets('phone, matches, first time', (t) => phone(t, 'matches_first', const Shell(start: Section.matches), before: (s) => s.matches.pose(DateTime.now(), const GameDay())));
  testWidgets('phone, match', (t) => phone(t, 'match', MatchPage(game: game(0), events: story), height: 1200, before: stadium));
  testWidgets('phone, match to come', (t) => phone(t, 'match_soon', MatchPage(game: game(5), events: const []), before: stadium));
  testWidgets('phone, league', (t) => phone(t, 'league', const LeaguePage(id: 's24'), before: stadium));
  testWidgets('phone, teams', (t) => phone(t, 'teams', const TeamsPage(), before: stadium));
  testWidgets('phone, match ticket', (t) => phone(t, 'match_ticket', TicketShow(at: 1.4, curtain: Curtain(), onDone: () {}, parts: matchTicket(game(0), 'beIN 1', now: night))));

  testWidgets('player', (t) => shoot(t, 'player', _film()));
  for (final p in ['info', 'people', 'similar']) {
    testWidgets('player, $p', (t) => shoot(t, 'player_$p', _film(p)));
  }
  testWidgets('player, small window', (t) => shoot(t, 'player_small', _film('similar'), width: 700, height: 500));
  testWidgets('player, series', (t) => shoot(t, 'player_series', _series()));
  testWidgets('player, episodes', (t) => shoot(t, 'player_episodes', _series(true)));
  testWidgets('player, channel', (t) => shoot(t, 'player_channel', _channel()));
  testWidgets('player, guide', (t) => shoot(t, 'player_guide', _channel(true)));
  testWidgets('changing a subscription', (t) => shoot(t, 'edit', LoginPage(edit: parseLogin('http://sample.invalid:8080', 'viewer', 'secret'))));

  for (final (name, page) in [('welcome', const WelcomePage()), ('profile', const ProfilePage()), ('ready', const ReadyPage())]) {
    testWidgets('first run, $name', (t) => shoot(t, 'first_$name', page));
    testWidgets('phone, first run, $name', (t) => phone(t, 'first_$name', page));
  }
  testWidgets('phone, getting ready', (t) => phone(t, 'first_loading', const ReadyPage(), before: (s) => s
    ..firstLoad = true
    ..refreshing = true
    ..partsDone = 1));
  testWidgets('phone, home', (t) => phone(t, 'home', const Shell()));
  testWidgets('phone, home, whole page', (t) => phone(t, 'home_long', const Shell(), height: 3300));
  testWidgets('phone, movies', (t) => phone(t, 'movies', const Shell(start: Section.movies)));
  testWidgets('phone, series list', (t) => phone(t, 'movies_long', const Shell(start: Section.series), height: 2000));
  testWidgets('phone, live', (t) => phone(t, 'live', const Shell(start: Section.live)));
  testWidgets('phone, live with a picture', (t) {
    LivePage.pretend = LiveFrame(name: 'رياضة 1', picture: CustomPaint(painter: _Scene('live')), onEnlarge: () {}, onClose: () {});
    addTearDown(() => LivePage.pretend = null);
    return phone(t, 'live_playing', const Shell(start: Section.live));
  });
  testWidgets('phone, movie', (t) => phone(t, 'movie', TitlePage(title: sample().movies.titles.first), height: 1500));
  testWidgets('phone, series', (t) => phone(t, 'series', TitlePage(title: sample().series.titles[1]), height: 1700));
  testWidgets('phone, person', (t) => phone(t, 'person', const PersonPage(person: Person('مخرج تجريبي', id: 99))));
  testWidgets('phone, settings', (t) => phone(t, 'settings', const Shell(start: Section.settings)));
  testWidgets('phone, playback settings', (t) => phone(t, 'settings_playback', const Scaffold(body: SettingsPage(start: SettingsTab.playback, open: true))));
  testWidgets('phone, account', (t) => phone(t, 'account', const Scaffold(body: SettingsPage(open: true)), before: (s) => s.cloud.pose(
      Session(access: '', refresh: '', until: DateTime(2100), user: 'x', email: 'name@example.com'),
      [Device(id: '1', name: 'iPhone', platform: 'ios', seen: DateTime.now()), Device(id: '2', name: 'HBN-PC', platform: 'windows', seen: DateTime.now().subtract(const Duration(hours: 3)))],
      {s.source})));
  testWidgets('phone, search', (t) => phone(t, 'search', const Stack(children: [
        Shell(), Positioned.fill(child: ColoredBox(color: Color(0xB3000000))), SearchPanel(start: 'سوق'),
      ])));
  const code = LinkCode(id: '0b7c1c2e-1111-4222-8333-444455556666', secret: 'kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk', number: '42');
  const invite = LinkCode(id: '0b7c1c2e-1111-4222-8333-444455556666', secret: 'kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk', invites: true);
  const guest = LinkGuest(id: 'x', name: 'Samsung SM-A556E', number: '42');
  testWidgets('link, enter', (t) => shoot(t, 'link_enter', const LinkPage(posed: (code, null))));
  testWidgets('link, invite', (t) => shoot(t, 'link_invite', const LinkPage(invite: true, posed: (invite, null))));
  testWidgets('link, guest', (t) => shoot(t, 'link_guest', const LinkPage(invite: true, posed: (invite, guest))));
  testWidgets('phone, link', (t) => phone(t, 'link', const LinkPage(scanned: invite, posed: (code, null))));
  void android() {
    Linking.pretend = 'scans';
    Bells.pretend = true;
    addTearDown(() {
      Linking.pretend = null;
      Bells.pretend = false;
    });
  }

  testWidgets('android, welcome', (t) {
    android();
    return phone(t, 'android_welcome', const WelcomePage());
  });
  testWidgets('android, series', (t) {
    android();
    return phone(t, 'android_series', TitlePage(title: sample().series.titles[1]));
  });
  testWidgets('android, playback settings', (t) {
    android();
    return phone(t, 'android_settings', const Scaffold(body: SettingsPage(start: SettingsTab.playback, open: true)), height: 1300);
  });
  testWidgets('android, update', (t) => phone(t, 'android_update', const Shell(), before: (s) => s.updates
    ..ready = '0.10.1'));
  testWidgets('welcome with a square code', (t) {
    Linking.pretend = 'shows';
    addTearDown(() => Linking.pretend = null);
    return shoot(t, 'first_welcome_code', const WelcomePage());
  });
  testWidgets('phone, first subscription', (t) => phone(t, 'login', const LoginPage()));
  testWidgets('phone, code', (t) => phone(t, 'code', const AccountPage(step: AccountStep.code, email: 'name@example.com')));
  testWidgets('phone, player', (t) => phone(t, 'player', _series(), lying: true));
  testWidgets('phone, player, episodes', (t) => phone(t, 'player_episodes', _series(true), lying: true));
}

/// The player as it stands over a film. [panel] is the one open under the bar.
Widget _film([String? panel]) => Builder(builder: (context) {
      final s = AppScope.of(context);
      final t = s.movies.titles.first;
      return FutureBuilder<Details>(
          future: s.details(t),
          builder: (_, d) => _over(
                name: PlayingName(name: t.name),
                bar: SeekBar(position: const Duration(minutes: 42, seconds: 10), duration: const Duration(hours: 1, minutes: 48), onSeek: (_) {}),
                tabs: const {'info': 'معلومات', 'people': 'الممثلين', 'similar': 'مشابه', 'versions': 'النسخة'},
                on: panel,
                panel: switch (panel) {
                  'info' => InfoPanel(title: t, details: d.data),
                  'people' => PeoplePanel(people: d.data!.cast, onPick: (_) {}),
                  'similar' => SimilarPanel(titles: s.movies.titles.take(16).toList(), onPick: (_) {}),
                  _ => null,
                },
              ));
    });

Widget _series([bool open = false]) => Builder(builder: (context) {
      final s = AppScope.of(context);
      final t = s.series.titles[1];
      return FutureBuilder<Details>(
          future: s.details(t),
          builder: (_, d) => _over(
                name: PlayingName(name: t.name, under: 'الموسم 1، الحلقة 4  |  عنوان الحلقة'),
                bar: SeekBar(position: const Duration(minutes: 12), duration: const Duration(minutes: 45), onSeek: (_) {}),
                tabs: const {'info': 'معلومات', 'episodes': 'الحلقات', 'next': 'الحلقة التالية', 'people': 'الممثلين', 'similar': 'مشابه'},
                on: open ? 'episodes' : null,
                panel: open ? EpisodesPanel(title: t, episodes: d.data!.episodes, now: 3, picture: 'wide', onPick: (_) {}) : null,
              ));
    });

Widget _channel([bool open = false]) => Builder(builder: (context) {
      final g = AppScope.of(context).groups.first;
      final now = DateTime(2026, 12, 27, 20, 40);
      return _over(
        live: true,
        name: PlayingName(name: g.name, under: 'مباراة الليلة', mark: ChannelLogo(g, size: 60)),
        bar: ProgrammeBar(start: DateTime(2026, 12, 27, 20), end: DateTime(2026, 12, 27, 22), done: .33),
        tabs: const {'list': 'القنوات', 'guide': 'الجدول', 'quality': 'الجودة'},
        on: open ? 'guide' : null,
        panel: open
            ? GuidePanel(now: now, guide: [
                for (final (i, n) in ['مباراة الليلة', 'الاستوديو التحليلي', 'أهداف الأسبوع', 'نشرة الرياضة', 'وثائقي الملاعب', 'إعادة المباراة'].indexed)
                  Programme(n, DateTime(2026, 12, 27, 20 + i), DateTime(2026, 12, 27, 21 + i)),
              ])
            : null,
      );
    });

Widget _over({required Widget name, required Widget bar, required Map<String, String> tabs, String? on, Widget? panel, bool live = false}) => Builder(builder: (context) {
      final phone = Phone.of(context);
      final small = phone ? 50.0 : 58.0;
      return Scaffold(
          body: Stack(fit: StackFit.expand, children: [
        CustomPaint(painter: _Scene('film')),
        PlayerChrome(
          name: name, bar: bar, panel: panel, badge: '1080p · 25', onBack: () {},
          centre: [
            BarIcon.soft(live ? Icons.skip_previous_rounded : Icons.replay_10_rounded, '', () {}, size: small),
            BarIcon.soft(Icons.pause_rounded, '', () {}, size: phone ? 62 : 72),
            BarIcon.soft(live ? Icons.skip_next_rounded : Icons.forward_10_rounded, '', () {}, size: small),
          ],
          tools: [
            BarMenu<int>(icon: Icons.subtitles_outlined, tip: '', items: () => const [], onSelected: (_) {}, onOpened: () {}, onClosed: () {}),
            if (live) BarIcon.plain(Icons.favorite_border, '', () {}) else BarMenu<int>(icon: Icons.speed_rounded, tip: '', items: () => const [], onSelected: (_) {}, onOpened: () {}, onClosed: () {}),
            BarIcon.plain(Icons.aspect_ratio_rounded, '', () {}),
            if (!phone) ...[VolumeControl(value: 70, onChanged: (_) {}, onMute: () {}), BarIcon.plain(Icons.fullscreen_rounded, '', () {})],
          ],
          tabs: [for (final e in tabs.entries) PlayerTab(e.value, () {}, on: e.key == on, icon: e.key == 'next' ? Icons.skip_next_rounded : null)],
        ),
      ]));
    });

Team _club(String n, String color) => Team(id: 's$n', name: n, color: int.parse('FF$color', radix: 16));

/// An evening with something of everything. The scores are invented.
GameDay _night(DateTime now) {
  var i = 0;
  Game g(String h, String hc, String a, String ac, {Sport sport = Sport.football, String league = 's24', int from = -33, Stage stage = Stage.live, String? minute, int? x, int? y, List<String> on = const [], int? period, String cup = ''}) =>
      Game(id: 's${i++}', sport: sport, league: league, cup: cup, start: now.add(Duration(minutes: from)), end: sport == Sport.tennis ? now.add(const Duration(hours: 2)) : null, stage: stage, minute: minute, home: _club(h, hc), away: _club(a, ac), hs: x, as: y, channels: on, period: period);
  return GameDay(checked: now, leagues: const {
    's24': League('s24', 'الدوري الإنجليزي الممتاز', order: 2, table: true), 's87': League('s87', 'دوري روشن السعودي', order: 4, table: true),
    'bnba': League('bnba', 'NBA', order: 20, table: true), 'tennis': League('tennis', 'التنس', order: 21),
  }, games: [
    g('فولهام', 'E9E5DF', 'أرسنال', 'DB0007', minute: '33', x: 1, y: 2, on: ['bein:1', 'bein:en1']),
    g('مانشستر يونايتد', 'DA291C', 'سندرلاند', 'EB172B', minute: '33', x: 2, y: 0, on: ['bein:4']),
    g('نيوكاسل', '241F20', 'نوتنغهام فورست', 'DD0000', minute: '32', x: 1, y: 1, on: ['bein:5']),
    g('كريستال بالاس', '1B458F', 'بورنموث', 'DA291C', minute: '33', x: 0, y: 0, on: ['bein:6']),
    g('أستون فيلا', '670E36', 'ليفربول', 'C8102E', from: 12, stage: Stage.soon, on: ['bein:2', 'bein:4k']),
    g('الاتحاد', 'F5D100', 'التعاون', 'F5B800', from: 40, stage: Stage.soon, league: 's87', on: ['thmanyah:any']),
    g('أتلانتا هوكس', 'E03A3E', 'شيكاغو بولز', 'CE1141', sport: Sport.basketball, league: 'bnba', from: -1100, stage: Stage.done, x: 112, y: 104),
    g('ساكرامنتو كينغز', '5A2D81', 'فيلادلفيا سفنتي سيكسرز', '006BB6', sport: Sport.basketball, league: 'bnba', from: -900, stage: Stage.done, x: 98, y: 109),
    g('اللاعب الأول', '2B62A6', 'اللاعب الثاني', 'E9E5DF', sport: Sport.tennis, league: 'tennis', cup: 'أستراليا المفتوحة', from: -50, on: ['bein:3']),
    g('دالاس مافريكس', '00538C', 'ميامي هيت', '98002E', sport: Sport.basketball, league: 'bnba', from: -70, minute: '05:21', period: 3, x: 78, y: 81, on: ['bein:1']),
  ]);
}

LeagueTable _table() => LeagueTable('الدوري الإنجليزي الممتاز', [
      ('', [
        for (final (i, (n, c)) in const [('أرسنال', 'DB0007'), ('مانشستر سيتي', '6CABDD'), ('برايتون', '0057B8'), ('ليفربول', 'C8102E'), ('أستون فيلا', '670E36'), ('ليدز يونايتد', 'FFCD00'), ('تشيلسي', '034694'), ('فولهام', 'E9E5DF'), ('توتنهام', '132257'), ('نيوكاسل', '241F20')].indexed)
          Placing(i + 1, _club(n, c), played: 17, won: 11 - i, draw: 5, lost: 1 + i, diff: 14 - i * 3, points: 38 - i * 3),
      ]),
    ]);
