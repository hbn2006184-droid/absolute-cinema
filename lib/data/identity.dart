import 'finder.dart';
import 'models.dart';

/// Asks TMDB. Null when nothing is there; an error when it could not be reached.
typedef Ask = Future<Map<String, dynamic>?> Function(String path, Map<String, String> query);

/// Which film a title of the source really is, and what says so. [tmdb] is null when nothing sure was found.
class Known {
  const Known(this.tmdb, this.how, {this.name = '', this.year, this.poster = '', this.others = 0});
  final int? tmdb;

  /// What agreed, in a word: number, poster, name, sound, only, people. For an unknown one, what was missing.
  final String how;
  final String name, poster;
  final int? year;

  /// How many films it could have been.
  final int others;
  bool get sure => tmdb != null;
}

class _Film {
  _Film(Map<String, dynamic> r, this.place)
      : id = (r['id'] as num).toInt(),
        names = {for (final n in [r['title'], r['name'], r['original_title'], r['original_name']]) if (n is String && n.trim().isNotEmpty) n},
        year = _yearOf(r),
        posters = {if (r['poster_path'] case final String p) p},
        votes = (r['vote_count'] as num?)?.toInt() ?? 0;
  final int id, votes, place;
  final int? year;
  final Set<String> names, posters;
  Likeness like = Likeness.none;
  bool poster = false;

  static int? _yearOf(Map<String, dynamic> r) {
    final d = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
    return d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null;
  }
}

final _arabic = RegExp('[\u0621-\u064a\u0671-\u06d3]'), _latin = RegExp('[A-Za-z\u00c0-\u024f]');
final _tmdbPicture = RegExp(r'(/[A-Za-z0-9]{20,}\.(?:jpg|jpeg|png|webp))(?:$|\?)');

/// Finds out which film each title of a source is. Two things have to agree before anything is said:
/// a wrong answer would show in every page, while no answer leaves things as they are.
class Recogniser {
  Recogniser(this.ask, {this.about});
  final Ask ask;

  /// What the source itself says of a title. Asked only when the rest did not settle it.
  final Future<Details?> Function(Title t)? about;

  /// The name as given, and each half of one written in two alphabets.
  static List<String> namesOf(Title t) {
    final words = wordsOf(t.rawName.isEmpty ? t.name : t.rawName, plain: false), whole = words.join(' ');
    final ar = words.where((w) => _arabic.hasMatch(w)).join(' '), la = words.where((w) => _latin.hasMatch(w)).join(' ');
    final numbers = words.where((w) => !_arabic.hasMatch(w) && !_latin.hasMatch(w)).toList();
    if (ar.isEmpty || la.isEmpty) return [whole];
    return [
      whole,
      for (final half in [la, ar]) if (half.replaceAll(' ', '').length >= 3) [half, ...numbers].join(' '),
    ];
  }

  static String? pictureOf(String url) => _tmdbPicture.firstMatch(url)?[1];

  Future<List<_Film>> _search(Title t, String name, String language, {int? year}) async {
    final j = await ask('/search/${t.kind == TitleKind.movie ? 'movie' : 'tv'}', {
      'query': name, 'language': language, 'include_adult': 'false', //
      if (year != null) (t.kind == TitleKind.movie ? 'primary_release_year' : 'first_air_date_year'): '$year',
    });
    final list = j?['results'];
    return [
      if (list is List)
        for (final (i, r) in list.indexed)
          if (r is Map<String, dynamic> && r['id'] is num) _Film(r, i),
    ];
  }

  Known _said(_Film f, String how) => Known(f.id, how, name: f.names.first, year: f.year, poster: f.posters.firstOrNull ?? '');

  /// The one that stands far above the others of its name, or null.
  _Film? _far(List<_Film> list, int times, int least) {
    final by = [...list]..sort((a, b) => b.votes.compareTo(a.votes));
    return by.first.votes >= least && (by.length < 2 || by.first.votes >= by[1].votes * times) ? by.first : null;
  }

  /// What the films found say together. [alone] tells that the search gave one answer only.
  Known? _judge(Title t, Iterable<_Film> all, int? year, {bool alone = false}) {
    int? off(_Film f) => year == null || f.year == null ? null : (f.year! - year).abs();
    bool near(_Film f) => (off(f) ?? 9) <= 1;
    final list = all.toList();
    final pictured = list.where((f) => f.poster && (f.like != Likeness.none || off(f) == null || near(f))).toList();
    if (t.tmdbId case final id?) {
      if (list.where((f) => f.id == id && (f.like.index >= Likeness.likely.index || f.poster || near(f))).firstOrNull case final f?) return _said(f, 'number');
      // The source's own number says otherwise: something is wrong with one of them.
      if (pictured.length != 1) return null;
    }
    if (pictured.length == 1) return _said(pictured.first, 'poster');
    if (pictured.length > 1) return null;
    final same = list.where((f) => f.like == Likeness.same).toList();
    if (year != null) {
      final right = same.where((f) => off(f) == 0).toList(), close = same.where(near).toList();
      for (final l in [right, close]) {
        if (l.length == 1) return _said(l.first, 'name');
        if (l.length > 1) return switch (_far(l, 10, 20)) { final f? => _said(f, 'name'), _ => null };
      }
      final heard = list.where((f) => f.like == Likeness.likely && off(f) == 0).toList();
      if (same.isEmpty && heard.length == 1) return _said(heard.first, 'sound');
      // TMDB found it under a name that it does not show, and the year agrees.
      if (alone && list.length == 1 && off(list.first) == 0) return _said(list.first, 'only');
      // Lists give films a wrong year seldom, series often.
      if (t.kind == TitleKind.movie) return null;
    }
    if (same.length == 1 && (same.first.votes >= 50 || list.length == 1)) return _said(same.first, 'name');
    if (same.length > 1) return switch (_far(same, 20, 200)) { final f? => _said(f, 'name'), _ => null };
    return null;
  }

  Future<Known> know(Title t) async {
    final names = namesOf(t), picture = pictureOf(t.poster);
    final found = <int, _Film>{};
    void take(List<_Film> list, List<String> mine) {
      for (final f in list) {
        final old = found.putIfAbsent(f.id, () => f);
        if (!identical(old, f)) {
          old.names.addAll(f.names);
          old.posters.addAll(f.posters);
        }
        for (final n in mine) {
          for (final o in f.names) {
            final l = likeness(n, o);
            if (l.index > old.like.index) old.like = l;
          }
        }
        old.poster = old.poster || (picture != null && old.posters.contains(picture));
      }
    }

    Known? answer;
    for (final name in names) {
      final ar = _arabic.hasMatch(name), language = ar ? 'ar' : 'en';
      if (name.trim().isEmpty) continue;
      // With the year first: it brings the right one up among many of the same name.
      if (t.year != null) {
        final list = await _search(t, name, language, year: t.year);
        take(list, names);
        answer = _judge(t, found.values, t.year, alone: name.contains(' '));
        if (answer != null) return answer;
      }
      final list = await _search(t, name, language);
      take(list, names);
      answer = _judge(t, found.values, t.year, alone: list.length == 1 && name.contains(' '));
      if (answer != null) return answer;
    }
    // Many lists take their pictures from TMDB. One film alone has each picture.
    if (picture != null && found.isNotEmpty) {
      final type = t.kind == TitleKind.movie ? 'movie' : 'tv';
      final likely = [...found.values]..sort((a, b) => a.like != b.like ? b.like.index - a.like.index : a.place - b.place);
      for (final f in likely.take(4)) {
        final j = await ask('/$type/${f.id}/images', const {});
        final all = j?['posters'];
        if (all is List && all.any((p) => p is Map && p['file_path'] == picture)) {
          f.poster = true;
          return _said(f, 'poster');
        }
      }
    }
    if (about != null) {
      if (await _deep(t, found, names) case final k?) return k;
    }
    return Known(null, found.isEmpty ? 'nothing' : 'unsure', others: found.values.where((f) => f.like.index >= Likeness.likely.index).length);
  }

  /// With the source's own page of the title: its number, its people, its year and length.
  Future<Known?> _deep(Title t, Map<int, _Film> found, List<String> names) async {
    final d = await about!(t);
    if (d == null) return null;
    final type = t.kind == TitleKind.movie ? 'movie' : 'tv', year = t.year ?? d.year;
    bool lasts(Object? minutes) => minutes is num && d.minutes > 0 && (minutes - d.minutes).abs() <= 3;
    if (d.tmdbId ?? t.tmdbId case final id?) {
      final j = await ask('/$type/$id', const {'language': 'en', 'append_to_response': 'alternative_titles,translations'});
      if (j != null) {
        final f = _Film(j, 0);
        final all = {...f.names, ...otherNames(j)};
        final like = all.any((o) => names.any((n) => likeness(n, o).index >= Likeness.likely.index));
        final near = year != null && f.year != null && (f.year! - year).abs() <= 1;
        if (like || (near && lasts(j['runtime']))) return _said(f, 'number');
      }
    }
    if (d.year != null && t.year == null) {
      if (_judge(t, found.values, d.year) case final k?) return k;
    }
    if (t.kind != TitleKind.movie || year == null) return null;
    for (final (person, job) in [if (d.director.isNotEmpty) (d.director.split(RegExp('[,،/&]')).first.trim(), true), for (final p in d.cast.take(2)) (p.name, false)]) {
      if (person.length < 4) continue;
      final j = await ask('/search/person', {'query': person, 'language': 'en'});
      final who = (j?['results'] as List?)?.whereType<Map<String, dynamic>>().firstOrNull;
      if (who == null) continue;
      final c = await ask('/person/${who['id']}/movie_credits', const {'language': 'en'});
      final works = [
        for (final r in (c?[job ? 'crew' : 'cast'] as List? ?? const []).whereType<Map<String, dynamic>>())
          if (!job || r['job'] == 'Director') _Film(r, 0),
      ].where((f) => f.year != null && (f.year! - year).abs() <= 1).toList();
      final named = works.where((f) => f.names.any((o) => names.any((n) => likeness(n, o).index >= Likeness.likely.index))).toList();
      if ({for (final f in named) f.id}.length == 1) return _said(named.first, 'people');
      if (d.minutes <= 0) continue;
      final long = <int, _Film>{};
      for (final f in works.where((f) => f.year == year).take(6)) {
        if (lasts((await ask('/movie/${f.id}', const {'language': 'en'}))?['runtime'])) long[f.id] = f;
      }
      if (job && long.length == 1) return _said(long.values.first, 'people');
    }
    return null;
  }
}

/// The names other countries know a title by, out of TMDB's page of it.
Iterable<String> otherNames(Map<String, dynamic> j) sync* {
  final alt = j['alternative_titles'], tr = j['translations'];
  for (final a in [if (alt is Map) ...(alt['titles'] ?? alt['results']) as List? ?? const []]) {
    if (a is Map && a['title'] is String) yield a['title'] as String;
  }
  for (final a in [if (tr is Map) ...tr['translations'] as List? ?? const []]) {
    final data = a is Map ? a['data'] : null;
    final n = data is Map ? data['title'] ?? data['name'] : null;
    if (n is String && n.isNotEmpty) yield n;
  }
}
