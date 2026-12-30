import 'dart:async';

import 'finder.dart';
import 'grouping.dart' show cleanTitle;
import 'models.dart';

/// Asks TMDB. Null when nothing is there; an error when it could not be reached.
typedef Ask = Future<Map<String, dynamic>?> Function(String path, Map<String, String> query);

/// Which film a title of the source really is, and what says so. [tmdb] is null when nothing sure was found.
class Known {
  const Known(this.tmdb, this.how, {this.name = '', this.year, this.poster = '', this.others = 0, this.names = const []});
  final int? tmdb;

  /// What agreed, in a word: number, poster, name, sound, people, language, famous. For an unknown one, what was missing.
  final String how;
  final String name, poster;

  /// Every name it was seen under.
  final List<String> names;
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
        votes = (r['vote_count'] as num?)?.toInt() ?? 0,
        language = '${r['original_language'] ?? ''}';
  final int id, votes, place;
  final int? year;
  final String language;
  final Set<String> names, posters;
  Likeness like = Likeness.none;
  bool poster = false;

  /// The very name, its "the" and "a" too: "The Road" is not "Road".
  bool exact = false;

  static int? _yearOf(Map<String, dynamic> r) {
    final d = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
    return d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null;
  }
}

final _arabic = RegExp('[\u0621-\u064a\u0671-\u06d3]'), _latin = RegExp('[A-Za-z\u00c0-\u024f]');
final _marks = RegExp('[\u0640\u064b-\u0652\u0670]');

/// What a tag or a category says of the language a film was made in.
final _made = <String, RegExp>{
  'tr': RegExp(r'(?<![a-z])(tr|tur|turk\w*|türk\w*)(?![a-z])|تركي', caseSensitive: false),
  'ko': RegExp(r'(?<![a-z])(kr|kor|korea\w*|kdrama)(?![a-z])|كوري', caseSensitive: false),
  'hi te ta ml kn pa bn': RegExp(r'(?<![a-z])(hindi|indian?|bollywood|tamil|telugu|kannada|malayalam|punjabi|bangla|bengali|marathi|gujrati|gujarati)(?![a-z])|هندي|هنديه', caseSensitive: false),
  'ur': RegExp(r'pakistan|باكستان', caseSensitive: false),
  'ja': RegExp(r'(?<![a-z])(jp|japan\w*|anime)(?![a-z])|ياباني|انمي|أنمي', caseSensitive: false),
  'fa': RegExp(r'(?<![a-z])(iran\w*|persian|farsi)(?![a-z])|[اإ]يران|فارسي', caseSensitive: false),
  'es': RegExp(r'(?<![a-z])(es|spanish)(?![a-z])|اسباني|إسباني', caseSensitive: false),
  'ar': RegExp(r'(?<![a-z])(egypt\w*|syria\w*|iraq\w*|khal[iy]e?j\w*)(?![a-z])|(?<![a-z])(gulf|shami|badawi|ramad\w*|morocc\w*|leban\w*|saudi)(?![a-z])|عربي|مصري|سوري|شامي|عراقي|خليجي|لبناني|مغربي|كويتي|سعودي|رمضان|بدوي', caseSensitive: false),
};
final _translated = RegExp(r'مترجم|مدبلج|(?<![a-z])(sub|subs|subbed|dubbed)(?![a-z])', caseSensitive: false);

/// The languages it may be from, and whether it is surely not an Arabic one. A list in many languages says nothing.
({Set<String> from, bool foreign}) hintOf(String raw, String category) {
  final tag = RegExp(r'^\s*[\[(|]*\s*([A-Z]{2,3})\s*[\])|:\-]').firstMatch(raw)?[1] ?? '';
  final said = [for (final e in _made.entries) if (e.value.hasMatch(category) || (const {'tr', 'ko', 'ja'}.contains(e.key) && e.value.hasMatch(tag))) e.key];
  // "Arabic subtitles" is no Arabic film.
  final foreign = _translated.hasMatch('$raw $category');
  if (foreign) said.remove('ar');
  return (from: said.length == 1 ? said.first.split(' ').toSet() : const {}, foreign: foreign);
}

/// The language a list writes its names in, when it is neither English nor Arabic. Such films may be from anywhere.
final _written = <String, RegExp>{
  'fr': RegExp(r'(?<![a-z])(fr|france|french|vf|vostfr)(?![a-z])|فرنس', caseSensitive: false),
  'fa': _made['fa']!,
  'es': RegExp(r'(?<![a-z])(spanish|latino|espa\w*)(?![a-z])|[اإ]سباني', caseSensitive: false),
  'de': RegExp(r'(?<![a-z])(german\w*|deutsch\w*)(?![a-z])|[اأ]لماني', caseSensitive: false),
  'it': RegExp(r'(?<![a-z])(ital\w*)(?![a-z])|[اإ]يطالي', caseSensitive: false),
};
String? _writtenIn(String raw, String category) => _written.entries.where((e) => e.value.hasMatch(category)).firstOrNull?.key ??
    (RegExp(r'^\s*[\[(|]*\s*FR\s*[\])|:\-]').hasMatch(raw) ? 'fr' : null);

final _years = RegExp(r'[(\[]?\s*\b((?:19|20)\d\d)\s*[-–—]\s*(?:(?:19|20)\d\d)?\s*[)\]]'), _twoYears = RegExp(r'\b((?:19|20)\d\d)\s*[(\[]\s*(?:19|20)\d\d\s*[)\]]');
final _added = RegExp(r'(?<= )FR\s*$|\b(unrated|multi[- ]?sub)\b|صفحة imdb\s*\d*', caseSensitive: false);
final _nth = RegExp(r'(?<=\s)(?:ج|الجزء)\s*[\d٠-٩]+(?=\s|$|\()');

const _copyWords = 'english|hindi|tamil|telugu|telegu|kannada|malayaa?lam|bangla|bengali|marathi|guj[a]?rati|punjabi?|urdu|bhojpuri|turkish|french|freanch|spanish|german|italian|'
    'portuguese|russian|korean|japanese|chinese|thai|arabic|persian|hin|eng|en|ar|fr|tam|tel|mal|ma|kan|kor|ban|ben|spa|tha|jap|jpn|pun|mar|multi|languages?|lang|audio|dual|'
    'hindidub|dub|dubbed|sub|subs|subbed|hd|fhd|uhd|sd|4k|hq|pre|predvd|pre-?dvd|dvd|dvdscr|cam|hdcam|hdts|hdtc|web|complete|uncut|proper';
final _copyBox = RegExp('[\\[({]\\s*(?:(?:$_copyWords)[\\s,+&/|-]*)+[\\])}]', caseSensitive: false);
final _copyLoose = RegExp(r'(?<![a-z])(pre-?dvd|hdcam|hdts|dvdscr|fhd|uhd|hq|complete)(?![a-z])', caseSensitive: false);
final _file = RegExp(r'[\s.\[(_-]+(?:480p|540p|720p|1080p|2160p|web-?dl|web-?rip|blu-?ray|b[rd]rip|hdrip|dvdrip|hdtv|x26[45]|h\.?26[45]|xvid)(?![a-z0-9]).*$', caseSensitive: false);
final _cut = RegExp(r'(?<=[\s.])(extended|remastered|theatrical|directors? cut|akwam|yify)(?=[\s.]|$)', caseSensitive: false);

/// "Walk.the.Line.EXTENDED.2005.720p.BrRip" and "Haq [Telugu PreDVD]" name a file or a copy; the film is what is left.
String _unwrapped(String raw) {
  var s = raw.replaceFirst(_file, ' ');
  if (!s.trim().contains(' ') && '.'.allMatches(s).length >= 2 || RegExp(r'\w\.(19|20)\d\d(\.|\s*$)').hasMatch(s)) s = s.replaceAll('.', ' ');
  s = s.replaceAll(_cut, ' ').replaceAll(_copyBox, ' ').replaceAll(_copyLoose, ' ');
  // "2022 Plan A Plan B - 2022"
  s = s.replaceFirstMapped(RegExp(r'^\s*((?:19|20)\d\d)\s+(.*\b\1\b.*)$'), (m) => m[2]!);
  s = s.trim();
  return s.isEmpty ? raw : s;
}

/// The one year a category is for: "ENGLISH 2024 - AR SUB". Ranges and collections say nothing.
int? yearOfList(String category) {
  final all = {for (final m in RegExp(r'(?<!\d)((?:19|20)\d\d)(?!\d)').allMatches(category)) int.parse(m[1]!)};
  return all.length == 1 && !RegExp(r'\d{4}\s*[-–/]\s*\d').hasMatch(category) ? all.first : null;
}

/// The name without what lists add to it: "(2020-2026)" is when a series began and ended, "ج2" its second part.
Title tidied(Title t) {
  final raw = t.rawName.isEmpty ? t.name : t.rawName;
  var s = _unwrapped(raw)
      .replaceAllMapped(_years, (m) => ' (${m[1]}) ')
      .replaceAllMapped(_twoYears, (m) => ' (${m[1]}) ')
      .replaceAll(_added, ' ')
      .replaceAll(_nth, ' ')
      .trim();
  s = t.kind == TitleKind.series ? s.replaceFirst(RegExp(r'^\d{1,2}\s+(?=[ء-ي])'), '') : s;
  if (s == raw || s.isEmpty) return t;
  return Title(kind: t.kind, id: t.id, key: t.key, name: t.name, rawName: s, poster: t.poster, year: cleanTitle(s).$2 ?? t.year, categoryId: t.categoryId, tmdbId: t.tmdbId, ext: t.ext);
}

/// French names often come without their apostrophe: "lécole" is "l'école".
Iterable<String> _apostrophes(String name) sync* {
  final words = name.split(' ');
  for (final (i, w) in words.indexed) {
    if (!RegExp(r'^[ldjnsc][aeiouyhàâéèêëîïôû]\p{L}{2,}$', unicode: true).hasMatch(w)) continue;
    yield [...words.take(i), "${w[0]}'${w.substring(1)}", ...words.skip(i + 1)].join(' ');
  }
}

final _tmdbPicture = RegExp(r'(/[A-Za-z0-9]{20,}\.(?:jpg|jpeg|png|webp))(?:$|\?)');

/// Finds out which film each title of a source is. Two things have to agree before anything is said:
/// a wrong answer would show in every page, while no answer leaves things as they are.
class Recogniser {
  static final _article = RegExp(r'^(the|an?)\s', caseSensitive: false);
  static String _very(String s) => _article.firstMatch(s.trimLeft())?[1]?.toLowerCase() ?? '';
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

  static final _asian = RegExp(r'(?<![a-z])asian?(?![a-z])|[اآ]سيوي', caseSensitive: false);
  static final _shown = <String, Future<Map<String, _Film>>>{};

  /// The posters TMDB shows for the films of one language and year. Asked once for all titles.
  Future<Map<String, _Film>> _pictures(TitleKind kind, String language, int year) {
    final key = '${kind.name}/$language/$year';
    return _shown[key] ??= () async {
      try {
        final out = <String, _Film>{};
        for (final shown in {'ar', 'en'}) {
          for (var page = 1, last = 1; page <= last && page <= 8; page++) {
            final j = await ask('/discover/${kind == TitleKind.movie ? 'movie' : 'tv'}', {
              'language': shown, 'with_original_language': language, 'sort_by': 'popularity.desc', 'include_adult': 'false', 'page': '$page', //
              (kind == TitleKind.movie ? 'primary_release_year' : 'first_air_date_year'): '$year',
            });
            last = (j?['total_pages'] as num?)?.toInt() ?? 1;
            for (final r in (j?['results'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
              final f = _Film(r, 0);
              for (final p in f.posters) {
                out[p] = f;
              }
            }
          }
        }
        return out;
      } catch (_) {
        unawaited(_shown.remove(key));
        rethrow;
      }
    }();
  }

  Known _said(_Film f, String how) => Known(f.id, how, name: f.names.first, year: f.year, poster: f.posters.firstOrNull ?? '', names: f.names.toList());

  /// The one that stands far above the others of its name, or null.
  _Film? _far(List<_Film> list, int times, int least) {
    final by = [...list]..sort((a, b) => b.votes.compareTo(a.votes));
    return by.first.votes >= least && (by.length < 2 || by.first.votes >= by[1].votes * times) ? by.first : null;
  }

  /// What the films found say together. [last] is when nothing more will be asked, so less sure ways may speak.
  Known? _judge(Title t, Iterable<_Film> all, int? year, ({Set<String> from, bool foreign}) hint, {bool last = false}) {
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
    // A film made in another language than the list says is another film of the same name.
    bool fits(_Film f) => (hint.from.isEmpty || hint.from.contains(f.language)) && !(hint.foreign && f.language == 'ar');
    final alike = list.where((f) => f.like == Likeness.same).toList(), fitting = alike.where(fits).toList();
    // Lists put films under the wrong country too, so with a year the country only chooses between films.
    final same = fitting.isNotEmpty || year == null ? fitting : alike;
    if (year != null) {
      final right = same.where((f) => off(f) == 0).toList(), close = same.where(near).toList();
      // The year speaks for one film and the exact name for another.
      if (close.any((f) => f.exact) && right.isNotEmpty && !right.any((f) => f.exact)) return null;
      // Two films of one name and one year.
      if (right.length > 1) return switch (_far(right, 20, 100)) { final f? => _said(f, 'name'), _ => null };
      if (close.length == 1 && (off(close.first) == 0 || last)) return _said(close.first, 'name');
      if (close.length > 1) {
        // A little known film of the very year may stand beside a famous one that the list gave the next year.
        if (right.length == 1 && close.every((f) => identical(f, right.first) || f.votes < 20 * (right.first.votes + 5))) return _said(right.first, 'name');
        return switch (_far(close, 20, 100)) { final f? => _said(f, 'name'), _ => null };
      }
      if (!last) return null;
      final heard = list.where((f) => f.like == Likeness.likely && off(f) == 0 && fits(f)).toList();
      if (same.isEmpty && heard.length == 1) return _said(heard.first, 'sound');
      // Lists give films a wrong year seldom; series often carry the year of their newest season.
      if (t.kind == TitleKind.movie || list.any((f) => off(f) == 0)) return null;
      final before = same.where((f) => f.year != null && f.year! < year).toList();
      return before.length == 1 && before.first.votes >= 20 && before.first.names.any((n) => n.trim().contains(' ')) ? _said(before.first, 'name') : null;
    }
    if (!last) return null;
    // Without a year the name must be a rare one, or the language must agree too.
    if (same.length == 1) {
      final f = same.first;
      final long = f.names.any((n) => n.trim().split(RegExp(r'\s+')).length >= 3);
      if (hint.from.isNotEmpty) return f.votes >= 5 || long ? _said(f, 'language') : null;
      // A long name that TMDB knows only once.
      if (long && list.length <= 3 && f.votes >= 3) return _said(f, 'name');
      final rivals = list.where((o) => o != f && (o.like.index >= Likeness.likely.index || (o.like == Likeness.none && o.place < f.place)) && fits(o) && o.votes * 5 > f.votes);
      return f.votes >= 20 && rivals.isEmpty ? _said(f, 'name') : null;
    }
    if (same.length > 1) {
      return switch (hint.from.isNotEmpty ? _far(same, 10, 20) : _far(same, 100, 1000)) { final f? when f.exact => _said(f, 'famous'), _ => null };
    }
    return null;
  }

  Future<Known> know(Title listed, {String category = ''}) async {
    final t = tidied(listed), written = _writtenIn(listed.rawName, category);
    final article = _very(cleanTitle((t.rawName.isEmpty ? t.name : t.rawName).replaceFirst(RegExp(r'^\s*[\[(|]*\s*[A-Z]{2,4}\s*[\])|:]+\s*'), '')).$1);
    final names = namesOf(t), picture = pictureOf(t.poster), hint = hintOf(t.rawName, category);
    final found = <int, _Film>{};
    void take(List<_Film> list) {
      for (final f in list) {
        final old = found.putIfAbsent(f.id, () => f);
        if (!identical(old, f)) {
          old.names.addAll(f.names);
          old.posters.addAll(f.posters);
        }
        for (final n in names) {
          for (final o in f.names) {
            final l = likeness(n, o);
            if (l.index > old.like.index) old.like = l;
            if (l == Likeness.same && (_arabic.hasMatch(o) || article == _very(o))) old.exact = true;
          }
        }
        old.poster = old.poster || (picture != null && old.posters.contains(picture));
      }
    }

    for (final whole in names) {
      final bare = whole.replaceAll(_marks, '');
      for (final name in {whole, bare}) {
        if (name.trim().isEmpty) continue;
        final language = written == 'fa' || (written != null && !_arabic.hasMatch(name)) ? written! : _arabic.hasMatch(name) ? 'ar' : 'en';
        var list = await _search(t, name, language);
        if (list.isEmpty && written == 'fr') {
          for (final other in _apostrophes(name).take(3)) {
            list = await _search(t, other, language);
            if (list.isNotEmpty) break;
          }
        }
        take(list);
        if (_judge(t, found.values, t.year, hint) case final k?) return k;
        // With the year it comes up among many of the same name.
        if (t.year != null && (list.length > 8 || list.isEmpty)) {
          take(await _search(t, name, language, year: t.year));
          if (_judge(t, found.values, t.year, hint) case final k?) return k;
        }
        if (language == written && !_arabic.hasMatch(name)) {
          final more = await _search(t, name, 'en');
          take(more);
          if (_judge(t, found.values, t.year, hint) case final k?) return k;
          list = [...list, ...more];
        }
        if (list.isNotEmpty) break;
      }
    }
    // Many lists take their pictures from TMDB. One film alone has each picture.
    if (picture != null && found.isNotEmpty) {
      final type = t.kind == TitleKind.movie ? 'movie' : 'tv';
      final likely = [...found.values]..sort((a, b) => a.like != b.like ? b.like.index - a.like.index : a.place - b.place);
      likely.removeWhere((f) => t.year != null && f.year != null && (f.year! - t.year!).abs() > 1);
      for (final f in likely.take(10)) {
        final j = await ask('/$type/${f.id}/images', const {});
        final all = j?['posters'];
        if (all is List && all.any((p) => p is Map && p['file_path'] == picture)) {
          f.poster = true;
          return _said(f, 'poster');
        }
      }
    }
    // TMDB finds a film by all its names, but shows only two of them. The others are asked for.
    if (!found.values.any((f) => f.like == Likeness.same)) {
      final type = t.kind == TitleKind.movie ? 'movie' : 'tv';
      final near = found.values.where((f) => t.year == null || f.year == null || (f.year! - t.year!).abs() <= 1).toList()..sort((a, b) => a.place - b.place);
      for (final f in near.take(4)) {
        final j = await ask('/$type/${f.id}', const {'append_to_response': 'alternative_titles,translations'});
        if (j == null) continue;
        for (final o in otherNames(j)) {
          for (final n in names) {
            final l = likeness(n, o);
            if (l.index > f.like.index) f.like = l;
            if (l == Likeness.same && (_arabic.hasMatch(o) || article == _very(o))) f.exact = true;
          }
        }
      }
    }
    // The very picture of the list, among all films of its country and year, whatever they are called there.
    if (picture != null && t.year != null) {
      final from = hint.from.isNotEmpty ? hint.from : _asian.hasMatch(category) ? const {'ko', 'zh', 'ja', 'th'} : const <String>{};
      for (final language in from.take(4)) {
        if ((await _pictures(t.kind, language, t.year!))[picture] case final f?) return _said(f, 'poster');
      }
    }
    if (_judge(t, found.values, t.year, hint, last: true) case final k? when !const {'famous', 'language'}.contains(k.how) || about == null) return k;
    // Without a year of its own, the year its category is for tells between films of one name.
    if (yearOfList(category) case final y? when t.year == null) {
      // Any other film of that name and time has to be seen first.
      for (final other in [y, y - 1]) {
        take(await _search(t, names.first, _arabic.hasMatch(names.first) ? 'ar' : 'en', year: other));
      }
      final close = found.values.where((f) => f.like == Likeness.same && f.exact && f.year != null && (f.year! - y).abs() <= 1 && !(hint.foreign && f.language == 'ar')).toList();
      if (close.length == 1 && close.first.votes >= 3) return _said(close.first, 'category');
    }
    if (about != null) {
      final d = await about!(t);
      if (d != null) {
        if (await _deep(t, d, found, names, hint) case final k?) return k;
      }
      // Its own page gives no year either, so nothing speaks against the famous one.
      if (d?.year == null) {
        if (_judge(t, found.values, t.year, hint, last: true) case final k?) return k;
      }
    }
    return Known(null, found.isEmpty ? 'nothing' : 'unsure', others: found.values.where((f) => f.like.index >= Likeness.likely.index).length);
  }

  /// With the source's own page of the title: its number, its people, its year and length.
  Future<Known?> _deep(Title t, Details d, Map<int, _Film> found, List<String> names, ({Set<String> from, bool foreign}) hint) async {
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
      if (_judge(t, found.values, d.year, hint, last: true) case final k?) return k;
      for (final n in names) {
        for (final f in await _search(t, n, _arabic.hasMatch(n) ? 'ar' : 'en', year: d.year)) {
          final old = found.putIfAbsent(f.id, () => f);
          for (final o in f.names) {
            for (final m in names) {
              final l = likeness(m, o);
              if (l.index > old.like.index) old.like = l;
            }
          }
        }
      }
      if (_judge(t, found.values, d.year, hint, last: true) case final k?) return k;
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
