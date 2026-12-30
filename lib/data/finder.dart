import 'dart:isolate';

import 'grouping.dart';
import 'models.dart';

/// How alike two names are. Only [same] can be believed by itself; the others ask for something more to agree.
enum Likeness { none, maybe, likely, same }

const _folded = {
  'ş': 's', 'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ü': 'u', 'â': 'a', 'î': 'i', 'û': 'u', 'á': 'a', 'à': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'í': 'i', 'ì': 'i', 'ï': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o', 'ú': 'u', 'ù': 'u',
  'ñ': 'n', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', '\u0307': '',
  'ی': 'ي', 'ک': 'ك', 'ە': 'ه', 'ۀ': 'ه', 'ژ': 'ز',
};
// "TR", "[EN]" and the like, which say where a copy comes from and nothing about the film.
final _origin = RegExp(r'^\s*[\[(|]*\s*[A-Z]{2,4}\s*(?:[\])|:]+|-\s)\s*|[\[(]\s*[A-Za-z]{2,5}\s*[\])]');
final _quote = RegExp("['’‘`´′]"), _apart = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true), _part = RegExp(r'^s\d{1,2}(e\d{1,3})?$');
const _idle = {'the', 'a', 'an', 'and', 'مسلسل', 'فيلم', 'فلم', 'cam', 'hdcam', 'hdts', 'series', 'complete', 'كامل'};
const _roman = {'ii': '2', 'iii': '3', 'iv': '4', 'vi': '6', 'vii': '7', 'viii': '8', 'ix': '9'};
const _seasons = {'season', 'الموسم', 'موسم', 'sezon'};

/// A name's words, without what differs from one list to another. Not [plain], they keep their own letters, fit for asking others.
List<String> wordsOf(String name, {bool plain = true}) {
  var s = cleanTitle(name.replaceAll(_origin, ' ').replaceAll('-', ' ')).$1;
  s = (plain ? loose(s) : s.toLowerCase()).replaceAll(_quote, '');
  s = s.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}');
  if (plain) _folded.forEach((k, v) => s = s.replaceAll(k, v));
  final all = s.split(_apart).where((w) => w.isNotEmpty).toList(), out = <String>[];
  for (var i = 0; i < all.length; i++) {
    final w = all[i];
    if (_seasons.contains(w) && i > 0) {
      i++; // And its number.
    } else if (!_idle.contains(w) && !_part.hasMatch(w)) {
      out.add(plain ? _roman[w] ?? w : w);
    }
  }
  return out.isEmpty ? all : out;
}

const _two = {'sh': 's', 'ch': 's', 'th': 't', 'ph': 'f', 'kh': 'h', 'gh': 'g', 'dh': 'd', 'ck': 'k', 'تش': 's'};
const _sounds = {
  'b': 'b', 'p': 'b', 'ب': 'b', 't': 't', 'ت': 't', 'ط': 't', 'ث': 't', 'j': 'g', 'g': 'g', 'ج': 'g', 'غ': 'g', 'c': 'k', 'k': 'k', 'q': 'k', //
  'ك': 'k', 'ق': 'k', 'x': 'ks', 's': 's', 'س': 's', 'ش': 's', 'ص': 's', 'z': 'z', 'ز': 'z', 'ذ': 'z', 'ظ': 'z', 'd': 'd', 'د': 'd', 'ض': 'd',
  'r': 'r', 'ر': 'r', 'l': 'l', 'ل': 'l', 'm': 'm', 'م': 'm', 'n': 'n', 'ن': 'n', 'f': 'f', 'v': 'f', 'ف': 'f', 'h': 'h', 'ه': 'h', 'ح': 'h', 'خ': 'h',
};

/// How a word sounds without its vowels, the same in Arabic and Latin letters: "تيك", "تك" and "Tek" are all "tk".
String soundOf(String word) {
  var w = word;
  if (w.length > 4 && w.startsWith('ال')) w = w.substring(2);
  // A last h is hardly heard, and often stands for ة.
  if (w.length > 2 && (w.endsWith('h') || w.endsWith('ه')) && !RegExp(r'[sctpkgd]h$').hasMatch(w)) w = w.substring(0, w.length - 1);
  final out = StringBuffer();
  var last = '';
  for (var i = 0; i < w.length; i++) {
    final pair = i + 1 < w.length ? _two[w.substring(i, i + 2)] : null, c = w[i];
    final s = pair ?? (RegExp(r'\d').hasMatch(c) ? c : _sounds[c] ?? '');
    if (pair != null) i++;
    if (s.isNotEmpty && s != last) out.write(s);
    last = s;
  }
  return '$out';
}

class _Shape {
  _Shape(String name) : words = wordsOf(name) {
    whole = words.join();
    heard = [for (final w in words) if (w != 'al' && w != 'el') soundOf(w)].where((s) => s.isNotEmpty).toList();
    sound = heard.join();
    numbers = words.where((w) => RegExp(r'^\d+$').hasMatch(w)).join(',');
  }
  final List<String> words;
  late final String whole, sound, numbers;
  late final List<String> heard;
}

bool _starts(List<String> long, List<String> short) {
  if (short.length >= long.length) return false;
  for (var i = 0; i < short.length; i++) {
    if (long[i] != short[i]) return false;
  }
  return true;
}

Likeness _alike(_Shape a, _Shape b) {
  if (a.whole.isEmpty || b.whole.isEmpty) return Likeness.none;
  if (a.whole == b.whole) return Likeness.same;
  if (a.numbers == b.numbers) {
    if (a.sound == b.sound && a.sound.length >= 4) return Likeness.likely;
    final n = a.whole.length < b.whole.length ? a.whole.length : b.whole.length;
    if (n >= 6 && nearly(a.whole, b.whole, n >= 12 ? 2 : 1)) return Likeness.likely;
  }
  final short = a.words.length < b.words.length ? a : b, long = identical(short, a) ? b : a;
  if (short.whole.length >= 4 && _starts(long.words, short.words)) return Likeness.maybe;
  if (short.sound.length >= 4 && _starts(long.heard, short.heard)) return Likeness.maybe;
  return Likeness.none;
}

Likeness likeness(String a, String b) => _alike(_Shape(a), _Shape(b));

/// Something found under a name, by its place in the list that was looked through.
typedef Hit = ({int at, Likeness like, bool? year});

/// Looks a film up by every name it is known under. Best first. [year] of a hit says whether the years agree, or null when one is not known.
List<Hit> lookUp(List<(String, int?)> list, Iterable<String> names, int? year, TitleKind kind) {
  final wanted = [for (final n in {...names}) if (n.trim().isNotEmpty) _Shape(n)];
  final out = <Hit>[];
  for (final (i, (name, y)) in list.indexed) {
    final s = _Shape(name);
    var best = Likeness.none;
    for (final w in wanted) {
      final l = _alike(w, s);
      if (l.index > best.index) best = l;
      if (best == Likeness.same) break;
    }
    if (best == Likeness.none) continue;
    final near = year == null || y == null ? null : (y - year).abs() <= 1;
    // Lists often give a series the year of its newest season, so there a difference says nothing.
    out.add((at: i, like: best, year: near == false && kind == TitleKind.series ? null : near));
  }
  int rank(Hit h) => (h.year == false ? 0 : h.like.index * 10) + (h.year == true ? 2 : 0) + h.like.index;
  return out..sort((a, b) => rank(b).compareTo(rank(a)));
}

Future<List<Hit>> lookUpAway(List<(String, int?)> list, List<String> names, int? year, TitleKind kind) =>
    Isolate.run(() => lookUp(list, names, year, kind));

/// Which episode of [list] the host means, or -1. Some lists count through all seasons and others begin again with each,
/// so where the numbers don't meet, [nth] does: its place from the very first episode.
int episodeAt(List<Episode> list, int season, int number, int nth) {
  final i = list.indexWhere((e) => e.season == season && e.number == number);
  if (i >= 0 || nth <= 0) return i;
  final main = list.where((e) => e.season > 0).toList();
  // Only a list without gaps can be counted through.
  final seasons = {for (final e in main) e.season}.toList()..sort();
  if (seasons.isEmpty || seasons.first != 1 || seasons.last != seasons.length) return -1;
  final inOrder = [for (final s in seasons) ...(main.where((e) => e.season == s).toList()..sort((a, b) => a.number.compareTo(b.number)))];
  for (final s in seasons) {
    final of = [for (final e in inOrder) if (e.season == s) e.number];
    if (of.first != 1 && s == 1 || of.last - of.first != of.length - 1) return -1;
  }
  // The same season is there, only not that far yet: another season's episode must not stand in for it.
  if (season > 1 && inOrder.any((e) => e.season == season && e.number == 1)) return -1;
  return nth <= inOrder.length ? list.indexOf(inOrder[nth - 1]) : -1;
}

/// The place of an episode from the very first one, or 0 when it can't be told.
int placeOfEpisode(List<Episode> list, Episode? e) {
  if (e == null || e.season <= 0) return 0;
  final main = list.where((x) => x.season > 0).toList();
  if (main.every((x) => x.season > 1)) return 0;
  return main.where((x) => x.season < e.season || (x.season == e.season && x.number <= e.number)).length;
}
