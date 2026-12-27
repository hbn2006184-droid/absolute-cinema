import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

import 'grouping.dart';

/// One film someone logged, or put on their watchlist when [wanted].
class LoggedFilm {
  const LoggedFilm(
      {required this.name, this.year, this.tmdbId, this.rating, this.at, this.poster = '', this.link = '', this.wanted = false});
  final String name, poster, link;
  final int? year, tmdbId;

  /// Half to five stars, or null when it was logged without one.
  final double? rating;
  final DateTime? at;
  final bool wanted;

  /// The same film from the feed and from an export file gets the same key.
  String get key => keyOf(name, year);
  static String keyOf(String name, int? year) => '${loose(normalize(name))}/${year ?? ''}';
}

class Member {
  const Member(this.name, this.shown, {this.me = false});
  final String name, shown;
  final bool me;
}

enum LetterboxdProblem {
  noMember('ماكو حساب عام بهذا الاسم'),
  unreachable('ما كدرنا نوصل لـ Letterboxd، تأكد من النت'),
  badFile('هذا مو ملف بيانات Letterboxd');

  const LetterboxdProblem(this.message);
  final String message;
}

class LetterboxdException implements Exception {
  const LetterboxdException(this.problem);
  final LetterboxdProblem problem;
}

/// Reads a member's public feed. Needs no login, and gives about the last fifty films.
class LetterboxdClient {
  LetterboxdClient({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;

  /// Takes a member name or a pasted profile address.
  static String? memberIn(String text) {
    final t = text.trim().replaceFirst('@', '');
    final name = RegExp(r'letterboxd\.com/([A-Za-z0-9_]+)').firstMatch(t)?[1] ?? t;
    return RegExp(r'^[A-Za-z0-9_]{2,30}$').hasMatch(name) ? name.toLowerCase() : null;
  }

  static Uri filmPage(int tmdbId) => Uri.https('letterboxd.com', '/tmdb/$tmdbId');

  /// The member's shown name and their films, newest first.
  Future<(String, List<LoggedFilm>)> member(String name) async {
    final http.Response res;
    try {
      res = await _http.get(Uri.https('letterboxd.com', '/$name/rss/'),
          headers: const {'User-Agent': 'AbsoluteCinema/0.4', 'Accept': 'application/rss+xml'}).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const LetterboxdException(LetterboxdProblem.unreachable);
    }
    if (res.statusCode == 404) throw const LetterboxdException(LetterboxdProblem.noMember);
    if (res.statusCode != 200) throw const LetterboxdException(LetterboxdProblem.unreachable);
    final text = utf8.decode(res.bodyBytes, allowMalformed: true);
    final shown = _plain(RegExp(r'<dc:creator>(.*?)</dc:creator>', dotAll: true).firstMatch(text)?[1] ?? '');
    return (shown.isEmpty ? name : shown, parseFeed(text));
  }

  static String _plain(String v) {
    final t = v.replaceAllMapped(RegExp(r'<!\[CDATA\[(.*?)\]\]>', dotAll: true), (m) => m[1]!);
    return t
        .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
            (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)))
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .trim();
  }

  static List<LoggedFilm> parseFeed(String xml) => [
        for (final item in RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(xml).map((m) => m[1]!))
          if (_film(item) case final f?) f,
      ];

  static LoggedFilm? _film(String item) {
    String tag(String name) =>
        _plain(RegExp('<$name(?: [^>]*)?>(.*?)</$name>', dotAll: true).firstMatch(item)?[1] ?? '');
    final name = tag('letterboxd:filmTitle');
    // Lists have no film in them, and series carry another number.
    if (name.isEmpty) return null;
    return LoggedFilm(
      name: name,
      year: int.tryParse(tag('letterboxd:filmYear')),
      tmdbId: int.tryParse(tag('tmdb:movieId')),
      rating: double.tryParse(tag('letterboxd:memberRating')),
      at: DateTime.tryParse(tag('letterboxd:watchedDate')),
      poster: RegExp(r'<img src="(https://[^"]+)"').firstMatch(tag('description'))?[1] ?? '',
      link: tag('link'),
    );
  }

  /// Films in the file Letterboxd's settings export: the whole ZIP, or one CSV out of it.
  static List<LoggedFilm> parseExport(List<int> bytes, String fileName) {
    final found = <String, LoggedFilm>{};
    void add(LoggedFilm f) {
      final k = '${f.wanted}/${f.key}';
      final old = found[k];
      found[k] = old == null
          ? f
          : LoggedFilm(
              name: f.name,
              year: f.year,
              rating: f.rating ?? old.rating,
              at: old.at == null || (f.at?.isAfter(old.at!) ?? false) ? f.at ?? old.at : old.at,
              wanted: f.wanted);
    }

    void read(String name, List<int> data) {
      final file = name.split('/').last.toLowerCase();
      for (final f in parseCsv(utf8.decode(data, allowMalformed: true), wanted: file.contains('watchlist'))) {
        add(f);
      }
    }

    try {
      if (bytes.length > 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
        const wanted = {'watched.csv', 'ratings.csv', 'diary.csv', 'watchlist.csv'};
        for (final f in ZipDecoder().decodeBytes(bytes)) {
          // Only the files at the top: the folders inside hold deleted entries and lists.
          if (f.isFile && wanted.contains(f.name.toLowerCase())) read(f.name, f.content as List<int>);
        }
      } else {
        read(fileName, bytes);
      }
    } catch (_) {
      throw const LetterboxdException(LetterboxdProblem.badFile);
    }
    if (found.isEmpty) throw const LetterboxdException(LetterboxdProblem.badFile);
    return found.values.toList();
  }

  static List<LoggedFilm> parseCsv(String text, {bool wanted = false}) {
    final rows = csvRows(text.startsWith('\uFEFF') ? text.substring(1) : text);
    if (rows.isEmpty) return const [];
    final head = [for (final h in rows.first) h.trim().toLowerCase()];
    final name = head.indexOf('name'), year = head.indexOf('year');
    if (name < 0 || year < 0) return const [];
    String cell(List<String> r, String column) {
      final i = head.indexOf(column);
      return i < 0 || i >= r.length ? '' : r[i].trim();
    }

    return [
      for (final r in rows.skip(1))
        if (cell(r, 'name').isNotEmpty)
          LoggedFilm(
            name: cell(r, 'name'),
            year: int.tryParse(cell(r, 'year')),
            rating: double.tryParse(cell(r, 'rating')),
            at: DateTime.tryParse(cell(r, 'watched date')) ?? DateTime.tryParse(cell(r, 'date')),
            wanted: wanted,
          ),
    ];
  }

  void close() => _http.close();
}

/// Rows of a comma-separated file, with quoted cells that may hold commas and line breaks.
List<List<String>> csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      endCell();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}
