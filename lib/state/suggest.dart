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

/// One title on the board, and why it was chosen.
class Suggestion {
  const Suggestion(this.title, {this.rating = 0, this.votes = 0, required this.why});
  final Title title;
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
  }
  final AppState app;
  final Random _random;

  TitleKind kind = TitleKind.movie;
  Taste taste = tastes.first;
  Span span = _spans[TitleKind.movie]!.first;
  Tongue tongue = tongues.first;

  /// Titles close to something the viewer watched, with its name.
  Map<String, String> alike = const {};

  final _shown = <String>{};
  final _pools = <String, Future<List<Suggestion>>>{};

  /// A rating means little when only a few people gave it.
  static bool worthy(Title t, {double least = 7, int votes = 1000}) => t.rating >= least && t.votes >= votes;

  void ask({TitleKind? kind, Taste? taste, Span? span, Tongue? tongue}) {
    if (kind != null && kind != this.kind) {
      // The same place in the other list: short stays short.
      final at = spansOf(this.kind).indexOf(this.span);
      this.kind = kind;
      this.span = spansOf(kind)[at < 0 ? 0 : at];
    }
    this.taste = taste ?? this.taste;
    this.span = span ?? this.span;
    this.tongue = tongue ?? this.tongue;
    app.store.setSetting('suggest', '${this.kind.name}|${this.taste.name}|${this.span.name}|${this.tongue.code}');
  }

  /// Ratings and votes the pool asks for, strict first.
  List<(double, int)> get _bars => tongue.votes > 0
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
    final key = '${app.source}|${kind.name}|${taste.name}|${span.name}|${tongue.code}|${app.tmdb == null}';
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
    final words = g.pattern.isEmpty ? null : RegExp(g.pattern, caseSensitive: false);
    if (db == null) {
      // Without TMDB there is only the source's own rating, and no way to ask for a length.
      return [
        for (final t in app.shelf(k).titles)
          if (t.rating >= 7 && t.rating <= 9.3 && t.poster.isNotEmpty && (words?.hasMatch(app.about(t)) ?? true))
            Suggestion(t, rating: t.rating, why: 'تقييمه عالي باشتراكك'),
      ]..sort((a, b) => b.rating.compareTo(a.rating));
    }
    final found = <String, Suggestion>{};
    final id = g.id(k);
    for (final (least, votes) in bars) {
      final filters = {
        'vote_average.gte': '$least',
        'vote_count.gte': '$votes',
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
          found[mine.key] = Suggestion(mine, rating: t.rating, votes: t.votes, why: _why(mine, t, g));
        }
        if (pages.last.isEmpty) break;
      }
      if (found.length >= 12) break;
    }
    return found.values.toList();
  }

  String _why(Title mine, Title t, Taste g) {
    final friends = app.letterboxd
        .about(t, const Details())
        .where((e) => !e.$1.me && (e.$2.rating ?? 0) >= 4)
        .toList();
    if (friends.length == 1) return '${friends.first.$1.shown} قيّمه عالي بـ Letterboxd';
    if (friends.isNotEmpty) return 'جماعتك بـ Letterboxd قيّموه عالي';
    if (alike[mine.key] case final seed?) return 'يشبه "$seed"';
    if (t.rating >= 8) return g.pattern.isEmpty ? 'من أعلى التقييمات' : 'من أعلى تقييمات ${g.name}';
    return 'تقييمه زين وشافوه هواي ناس';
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
    while (out.length < count && left.isNotEmpty) {
      var at = _random.nextDouble() * left.fold<double>(0, (a, p) => a + weight(p));
      final one = left.firstWhere((p) => (at -= weight(p)) < 0, orElse: () => left.last);
      left.remove(one);
      out.add(one);
      _shown.add(one.title.key);
    }
    return out;
  }
}
