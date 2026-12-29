import 'dart:math';

import '../data/models.dart';
import 'app_state.dart';

/// What the viewer asks for on the sign: "أريد فلم أكشن أقل من ساعتين".
class Taste {
  const Taste(this.name, this.pattern, {this.movie, this.series, this.few = false, this.japanese = false});
  final String name;

  /// Finds it in the words of the source, for what TMDB has no number for.
  final String pattern;

  /// TMDB's numbers. Series have fewer of them than films.
  final int? movie, series;

  /// Fewer people rate these, however good they are.
  final bool few, japanese;

  int? id(TitleKind k) => k == TitleKind.movie ? movie : series;
}

const tastes = [
  Taste('أي شي', ''),
  Taste('أكشن', r'action|أكشن|اكشن|حركة', movie: 28, series: 10759),
  Taste('كوميدي', r'comedy|كوميد', movie: 35, series: 35),
  Taste('دراما', r'drama|دراما', movie: 18, series: 18),
  Taste('جريمة', r'crime|جريمة|بوليس', movie: 80, series: 80),
  Taste('رعب', r'horror|رعب|مخيف', movie: 27, few: true),
  Taste('غموض', r'mystery|غموض|thriller|تشويق', movie: 9648, series: 9648),
  Taste('خيال علمي', r'sci-?fi|science fiction|خيال', movie: 878, series: 10765),
  Taste('رومانسي', r'romance|رومانس', movie: 10749, few: true),
  Taste('عائلي', r'family|عائل|أطفال|اطفال|kids', movie: 10751, series: 10751, few: true),
  Taste('أنمي', r'anime|animation|أنمي|انمي|كرتون', movie: 16, series: 16, few: true, japanese: true),
  Taste('إثارة', r'thriller|إثارة|اثارة|تشويق', movie: 53),
  Taste('مغامرات', r'adventure|مغامر', movie: 12, series: 10759),
  Taste('فانتازيا', r'fantasy|فانتازيا', movie: 14, series: 10765),
  Taste('حربي', r'\bwar\b|حرب', movie: 10752, series: 10768, few: true),
  Taste('تاريخي', r'history|historical|تاريخ', movie: 36, few: true),
  Taste('وثائقي', r'documentary|وثائق', movie: 99, series: 99, few: true),
];

/// How long there is to watch: a film, or one episode of a series.
class Span {
  const Span(this.name, {this.from = 0, this.to});
  final String name;
  final int from;
  final int? to;
}

const _spans = {
  TitleKind.movie: [
    Span('أي وقت'),
    Span('أقل من ساعة ونص', from: 40, to: 90),
    Span('أقل من ساعتين', from: 40, to: 120),
    Span('أكثر من ساعتين', from: 120),
  ],
  TitleKind.series: [
    Span('أي وقت'),
    Span('حلقته أقل من 30 د', from: 1, to: 30),
    Span('حلقته أقل من 45 د', from: 1, to: 45),
    Span('حلقته أكثر من 45 د', from: 45),
  ],
};
List<Span> spansOf(TitleKind k) => _spans[k]!;

/// The language a title was made in, and how many ratings its good ones usually have: few people outside rate them.
class Tongue {
  const Tongue(this.name, this.code, {this.votes = 0});
  final String name, code;
  final int votes;
}

const tongues = [
  Tongue('أي لغة', ''),
  Tongue('عربي', 'ar', votes: 12),
  Tongue('إنجليزي', 'en'),
  Tongue('تركي', 'tr', votes: 30),
  Tongue('كوري', 'ko', votes: 120),
  Tongue('هندي', 'hi', votes: 80),
  Tongue('ياباني', 'ja', votes: 200),
  Tongue('فارسي', 'fa', votes: 40),
  Tongue('فرنسي', 'fr', votes: 250),
  Tongue('إسباني', 'es', votes: 250),
  Tongue('إيطالي', 'it', votes: 200),
  Tongue('ألماني', 'de', votes: 150),
  Tongue('صيني', 'zh', votes: 120),
];

/// When a title came out, counted back from today or between two years.
class Era {
  const Era(this.name, {this.back, this.from, this.to, this.few = false});
  final String name;
  final int? back, from, to;

  /// Fewer people have rated these yet, or still do.
  final bool few;
  int? first(DateTime now) => back == null ? from : now.year - back!;
}

const eras = [
  Era('أي سنة'),
  Era('جديد', back: 1, few: true),
  Era('آخر 5 سنين', back: 5),
  Era('2010 إلى 2019', from: 2010, to: 2019),
  Era('2000 إلى 2009', from: 2000, to: 2009),
  Era('التسعينات', from: 1990, to: 1999),
  Era('قبل التسعينات', to: 1989, few: true),
];

/// What a story is about, in the words TMDB keeps it under. Any of them will do.
class Subject {
  const Subject(this.name, this.words, {this.id = 0});
  final String name;
  final List<String> words;

  /// The number of the first word, for when TMDB's search does not bring it up.
  final int id;
}

const subjects = [
  Subject('أي قصة', []),
  Subject('قصة حقيقية', ['based on true story'], id: 9672),
  Subject('سرقة', ['heist', 'bank robbery'], id: 10051),
  Subject('انتقام', ['revenge'], id: 9748),
  Subject('عصابات', ['mafia', 'gangster', 'organized crime'], id: 10391),
  Subject('قاتل متسلسل', ['serial killer'], id: 10714),
  Subject('سجن وهروب', ['prison', 'prison escape'], id: 378),
  Subject('جواسيس', ['spy', 'espionage'], id: 470),
  Subject('سفر عبر الزمن', ['time travel'], id: 4379),
  Subject('فضاء', ['space', 'space travel'], id: 9882),
  Subject('نهاية العالم', ['post-apocalyptic future', 'dystopia', 'zombie'], id: 4565),
  Subject('نجاة', ['survival'], id: 10349),
  Subject('أبطال خارقين', ['superhero'], id: 9715),
  Subject('عن رواية', ['based on novel or book'], id: 818),
];

/// How a title stands with the people who rated it.
enum Fame {
  known('معروف وتقييمه زين'),
  top('من الأعلى تقييماً'),
  hidden('زين وما ينعرف هواي');

  const Fame(this.label);
  final String label;
}

/// One title on the board, and why it was chosen.
class Suggestion {
  const Suggestion(this.title, {this.rating = 0, this.votes = 0, required this.why, this.tmdb, this.imdb = false, String poster = ''}) : _poster = poster;

  /// The same with IMDb's numbers.
  Suggestion rated(double rating, int votes) => Suggestion(title,
      rating: rating, votes: votes, imdb: true, tmdb: tmdb, poster: _poster, why: rating < 7.5 && why.startsWith('من أعلى') ? 'تقييمه زين' : why);
  final int? tmdb;
  final bool imdb;
  final Title title;
  final String _poster;

  /// TMDB's own picture first: a source sometimes gives one film the poster of its second part.
  String get poster => _poster.isEmpty ? title.poster : _poster;
  final double rating;
  final int votes;
  final String why;
}

/// Chooses what to watch: only titles the source has, not watched yet, that many people rated well.
class Suggest {
  Suggest(this.app, {Random? random}) : _random = random ?? Random() {
    final saved = (app.store.setting('suggest') ?? '').split('|');
    if (saved.length < 3) return;
    kind = TitleKind.values.asNameMap()[saved[0]] ?? kind;
    taste = tastes.where((t) => t.name == saved[1]).firstOrNull ?? taste;
    span = spansOf(kind).where((s) => s.name == saved[2]).firstOrNull ?? spansOf(kind).first;
    if (saved.length > 3) tongue = tongues.where((t) => t.code == saved[3]).firstOrNull ?? tongue;
    if (saved.length < 7) return;
    era = eras.where((e) => e.name == saved[4]).firstOrNull ?? era;
    subject = subjects.where((x) => x.name == saved[5]).firstOrNull ?? subject;
    fame = Fame.values.asNameMap()[saved[6]] ?? fame;
  }
  final AppState app;
  final Random _random;

  TitleKind kind = TitleKind.movie;
  Taste taste = tastes.first;
  Span span = _spans[TitleKind.movie]!.first;
  Tongue tongue = tongues.first;
  Era era = eras.first;
  Subject subject = subjects.first;
  Fame fame = Fame.known;

  /// Whether anything of the second line narrows the search.
  bool get narrowed => era != eras.first || subject != subjects.first || fame != Fame.known;

  /// Titles close to something the viewer watched, with its name.
  Map<String, String> alike = const {};

  final _shown = <String>{};
  final _pools = <String, Future<List<Suggestion>>>{};

  /// A rating means little when only a few people gave it.
  static bool worthy(Title t, {double least = 7, int votes = 1000}) => t.rating >= least && t.votes >= votes;

  void ask({TitleKind? kind, Taste? taste, Span? span, Tongue? tongue, Era? era, Subject? subject, Fame? fame}) {
    if (kind != null && kind != this.kind) {
      // The same place in the other list: short stays short.
      final at = spansOf(this.kind).indexOf(this.span);
      this.kind = kind;
      this.span = spansOf(kind)[at < 0 ? 0 : at];
    }
    this.taste = taste ?? this.taste;
    this.span = span ?? this.span;
    this.tongue = tongue ?? this.tongue;
    this.era = era ?? this.era;
    this.subject = subject ?? this.subject;
    this.fame = fame ?? this.fame;
    app.store.setSetting('suggest', '$_words');
  }

  String get _words => [kind.name, taste.name, span.name, tongue.code, era.name, subject.name, fame.name].join('|');

  /// Ratings and votes the pool asks for, strict first, and the most votes a title may have.
  List<(double, int, int?)> get _bars {
    // Every further wish leaves fewer titles, and fewer people who rated them.
    final part = (era.few ? .4 : 1.0) * (subject.words.isEmpty ? 1 : .4);
    int few(int n) => part == 1 ? n : max(10, (n * part).ceil());
    return switch (fame) {
      Fame.known => [for (final (r, n) in _known) (r, few(n), null)],
      Fame.top => [(8.0, few(_known.first.$2), null), (7.7, few(_known.first.$2 ~/ 2), null)],
      // Known to some hundreds, not to many thousands.
      Fame.hidden => [
          (7.2, max(10, few(_known.first.$2) ~/ 8), _known.first.$2),
          (6.8, max(8, few(_known.first.$2) ~/ 14), _known.first.$2),
        ],
    };
  }

  List<(double, int)> get _known => tongue.votes > 0
      ? [
          (7, taste.pattern.isEmpty ? tongue.votes : (tongue.votes * .6).ceil()),
          (6.5, (tongue.votes * .35).ceil()),
          if (tongue.votes < 100) (6, (tongue.votes * .25).ceil()),
        ]
      : [
        (7, taste.few ? 300 : (kind == TitleKind.movie ? 1000 : 400)),
        (6.5, taste.few ? 100 : (kind == TitleKind.movie ? 500 : 200)),
      ];

  Future<List<Suggestion>> _pool() async {
    final key = '${app.source}|$_words|${app.tmdb == null}';
    final list = await (_pools[key] ??= _find());
    // Nothing found may only mean no connection, so the next try asks again.
    if (list.length < 3) _pools.remove(key);
    return list;
  }

  Future<List<Suggestion>> _find() async {
    final db = app.tmdb;
    final k = kind;
    final g = taste;
    final time = span;
    final said = tongue;
    final bars = _bars;
    final now = DateTime.now(), first = era.first(now), last = era.to, wanted = subject.words, story = subject.id, how = fame;
    final words = g.pattern.isEmpty ? null : RegExp(g.pattern, caseSensitive: false);
    if (db == null) {
      // Without TMDB there is only the source's own rating, and no way to ask for a length.
      return [
        for (final t in app.shelf(k).titles)
          if (t.rating >= (how == Fame.top ? 8 : 7) &&
              t.rating <= 9.3 &&
              (first == null || (t.year ?? 0) >= first) &&
              (last == null || (t.year ?? 9999) <= last) &&
              t.poster.isNotEmpty && (words?.hasMatch(app.about(t)) ?? true))
            Suggestion(t, rating: t.rating, why: 'تقييمه عالي باشتراكك'),
      ]..sort((a, b) => b.rating.compareTo(a.rating));
    }
    final found = <String, Suggestion>{};
    final id = g.id(k);
    final about = wanted.isEmpty ? <int>[] : (await Future.wait(wanted.map(db.keyword))).nonNulls.toList();
    if (wanted.isNotEmpty && about.isEmpty) about.add(story);
    final date = k == TitleKind.movie ? 'primary_release_date' : 'first_air_date';
    for (final (least, votes, most) in bars) {
      final filters = {
        'vote_average.gte': '$least',
        'vote_count.gte': '$votes',
        if (most != null) 'vote_count.lte': '$most',
        if (first != null) '$date.gte': '$first-01-01',
        if (last != null) '$date.lte': '$last-12-31',
        if (about.isNotEmpty) 'with_keywords': about.join('|'),
        if (id != null) 'with_genres': '$id',
        if (said.code.isNotEmpty) 'with_original_language': said.code else if (g.japanese) 'with_original_language': 'ja',
        if (time.from > 0) 'with_runtime.gte': '${time.from}',
        if (time.to != null) 'with_runtime.lte': '${time.to}',
      };
      for (var page = 1; page <= 15 && found.length < 60; page += 5) {
        final pages = await Future.wait([for (var p = page; p < page + 5; p++) db.discover(k, filters, page: p)]);
        for (final t in pages.expand((l) => l)) {
          final mine = app.inSource(t);
          if (!mine.available || found.containsKey(mine.key)) continue;
          if (id == null && words != null && !words.hasMatch(app.about(mine))) continue;
          found[mine.key] = Suggestion(mine, rating: t.rating, votes: t.votes, why: _why(mine, t, g, how), tmdb: t.tmdbId, poster: t.poster);
        }
        if (pages.last.isEmpty) break;
      }
      if (found.length >= 12) break;
    }
    return found.values.toList();
  }

  String _why(Title mine, Title t, Taste g, Fame how) {
    final friends = app.letterboxd
        .about(t, const Details())
        .where((e) => !e.$1.me && (e.$2.rating ?? 0) >= 4)
        .toList();
    if (friends.length == 1) return '${friends.first.$1.shown} قيّمه عالي بـ Letterboxd';
    if (friends.isNotEmpty) return 'جماعتك بـ Letterboxd قيّموه عالي';
    if (alike[mine.key] case final seed?) return 'يشبه "$seed"';
    if (t.rating >= 8) return g.pattern.isEmpty ? 'من أعلى التقييمات' : 'من أعلى تقييمات ${g.name}';
    if (how == Fame.hidden) return 'تقييمه زين وما ينعرف هواي';
    return t.votes >= 1000 ? 'تقييمه زين وشافوه هواي ناس' : 'تقييمه زين';
  }

  /// Chosen titles for the shelves of the home page, whatever the sign says.
  final _best = <String, Future<List<Title>>>{};
  Future<List<Title>> best(TitleKind k) async {
    final db = app.tmdb;
    if (db == null) return app.shelf(k).top.where((t) => t.rating >= 7 && t.rating <= 9.3).toList();
    final key = '${app.source}|${k.name}';
    final list = await (_best[key] ??= () async {
      final pages = await Future.wait([
        for (var p = 1; p <= 10; p++)
          db.discover(k, {'vote_average.gte': '7', 'vote_count.gte': k == TitleKind.movie ? '1000' : '400'}, page: p),
      ]);
      return [
        for (final t in pages.expand((l) => l))
          if (app.inSource(t) case final m when m.available) m,
      ];
    }());
    if (list.isEmpty) _best.remove(key);
    return list;
  }

  /// "Lost Bullet 2" and "Lost Bullet: The End" both belong to "lost bullet".
  static String _family(String name) =>
      name.toLowerCase().split(RegExp(r'[:：]| - ')).first.replaceFirst(RegExp(r'\s+(part\s+)?(\d{1,2}|[ivx]{1,4})$'), '').trim();

  /// Up to [count] titles that were not on the board yet. Ones with a reason of their own come up more often.
  Future<List<Suggestion>> next(int count, {Iterable<String> besides = const []}) async {
    final pool = await _pool();
    bool fits(Suggestion p) =>
        !besides.contains(p.title.key) && app.watchedOf(p.title).done == 0 && app.lastProgress(p.title) == null;
    var left = pool.where((p) => fits(p) && !_shown.contains(p.title.key)).toList();
    if (left.length < count) {
      // All of them were shown: start over.
      _shown.removeAll(pool.map((p) => p.title.key));
      left = pool.where(fits).toList();
    }
    double weight(Suggestion p) => alike.containsKey(p.title.key) || p.why.contains('Letterboxd') ? 4 : 1;
    final out = <Suggestion>[];
    var passed = 0;
    final families = {for (final p in pool) if (besides.contains(p.title.key)) _family(p.title.name)};
    while (out.length < count && left.isNotEmpty) {
      // Two parts of one story side by side are hardly two suggestions.
      final others = left.where((p) => !families.contains(_family(p.title.name))).toList();
      final from = others.isEmpty ? left : others;
      var at = _random.nextDouble() * from.fold<double>(0, (a, p) => a + weight(p));
      final one = from.firstWhere((p) => (at -= weight(p)) < 0, orElse: () => from.last);
      left.remove(one);
      _shown.add(one.title.key);
      // The number under the poster is IMDb's, so it has to agree that the title is good.
      final score = await app.imdb.ask(one.title, tmdb: one.tmdb);
      final least = fame == Fame.top ? 7.5 : (tongue.votes > 0 && tongue.votes < 100 ? 5.8 : 6.3);
      if (score != null && score.rating < least && passed++ < 12) continue;
      families.add(_family(one.title.name));
      out.add(score == null ? one : one.rated(score.rating, score.votes));
    }
    return out;
  }
}
