import 'dart:convert';

import 'package:http/http.dart' as http;

import 'grouping.dart';
import 'models.dart';
import 'store.dart';

/// Reads titles, artwork, cast and trailers from TMDB. Answers are cached on the device.
class TmdbClient {
  TmdbClient(this.token, this.store, {http.Client? client}) : _http = client ?? http.Client();
  final String token;
  final Store store;
  final http.Client _http;

  static String image(Object? path, String size) =>
      path is String && path.isNotEmpty ? 'https://image.tmdb.org/t/p/$size$path' : '';
  static String _type(TitleKind k) => k == TitleKind.movie ? 'movie' : 'tv';

  /// TMDB gives two credentials: a short API key, sent in the address, and a long token, sent as a header.
  static final _shortKey = RegExp(r'^[0-9a-fA-F]{32}$');
  static String tidy(String pasted) =>
      pasted.replaceFirst(RegExp(r'^\s*bearer\s+', caseSensitive: false), '').replaceAll(RegExp(r'\s'), '');
  bool get _short => _shortKey.hasMatch(token);

  /// [uri] never holds the key, so it is safe to use as a cache name.
  Future<http.Response> _send(Uri uri) => _http.get(
        _short ? uri.replace(queryParameters: {...uri.queryParameters, 'api_key': token}) : uri,
        headers: {'Accept': 'application/json', if (!_short) 'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));

  /// True when TMDB accepts the token, null when it can't be reached.
  Future<bool?> accepted() async {
    try {
      final code = (await _send(Uri.https('api.themoviedb.org', '/3/authentication'))).statusCode;
      if (code == 200) return true;
      return code == 401 || code == 403 ? false : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _get(String path, Map<String, String> query, Duration maxAge) async {
    final uri = Uri.https('api.themoviedb.org', '/3$path', query);
    final key = 'tmdb:$uri';
    var body = store.cached(key, maxAge);
    if (body == null) {
      try {
        final res = await _send(uri);
        if (res.statusCode != 200) return null;
        body = utf8.decode(res.bodyBytes);
        store.cache(key, body);
      } catch (_) {
        return null;
      }
    }
    final json = jsonDecode(body);
    return json is Map<String, dynamic> ? json : null;
  }

  static List<Map<String, dynamic>> _maps(Object? v) =>
      v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];

  static int? _yearOf(Map<String, dynamic> r) {
    final d = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
    return d.length >= 4 ? int.tryParse(d.substring(0, 4)) : null;
  }

  static Title _title(TitleKind kind, Map<String, dynamic> r) {
    final name = '${r['title'] ?? r['name'] ?? ''}';
    final year = _yearOf(r);
    return Title(
      kind: kind,
      id: 'tmdb-${r['id']}',
      key: titleKey(kind, '${r['original_title'] ?? r['original_name'] ?? name}', year),
      name: name,
      rawName: '${r['original_title'] ?? r['original_name'] ?? ''}',
      poster: image(r['poster_path'], 'w342'),
      rating: (r['vote_average'] as num?)?.toDouble() ?? 0,
      year: year,
      tmdbId: r['id'] as int?,
      available: false,
    );
  }

  Future<List<Title>> trending(TitleKind kind) async {
    final json = await _get('/trending/${_type(kind)}/week', {'language': 'en'}, const Duration(hours: 12));
    return [for (final r in _maps(json?['results'])) _title(kind, r)];
  }

  /// Only a sure match counts: the same name, and a year at most one apart.
  Future<int?> find(Title t) async {
    if (t.tmdbId != null) return t.tmdbId;
    final want = normalize(t.name);
    for (final lang in const ['en', 'ar']) {
      final json = await _get('/search/${_type(t.kind)}', {'query': t.name, 'language': lang}, const Duration(days: 30));
      final same = [
        for (final r in _maps(json?['results']))
          if ([r['title'], r['name'], r['original_title'], r['original_name']].any((n) => n is String && normalize(n) == want)) r,
      ];
      if (t.year == null) {
        if (same.length == 1) return same.first['id'] as int?;
        continue;
      }
      for (final r in same) {
        final y = _yearOf(r);
        if (y != null && (y - t.year!).abs() <= 1) return r['id'] as int?;
      }
    }
    return null;
  }

  Future<Details?> details(TitleKind kind, int id) async {
    final movie = kind == TitleKind.movie;
    final j = await _get('/${_type(kind)}/$id', {
      'language': 'ar',
      'append_to_response': 'credits,videos,images,recommendations,translations,${movie ? 'release_dates' : 'content_ratings'}',
      'include_image_language': 'ar,en,null',
      'include_video_language': 'ar,en',
    }, const Duration(days: 14));
    return j == null ? null : parseDetails(kind, j);
  }

  static Details parseDetails(TitleKind kind, Map<String, dynamic> j) {
    Map<String, dynamic> sub(String k) => j[k] is Map<String, dynamic> ? j[k] as Map<String, dynamic> : const {};
    var plot = '${j['overview'] ?? ''}';
    if (plot.isEmpty) {
      final en = _maps(sub('translations')['translations']).where((t) => t['iso_639_1'] == 'en').firstOrNull;
      final data = en?['data'];
      if (data is Map) plot = '${data['overview'] ?? ''}';
    }
    final crew = _maps(sub('credits')['crew']);
    final directors = kind == TitleKind.movie
        ? crew.where((c) => c['job'] == 'Director').map((c) => '${c['name']}')
        : _maps(j['created_by']).map((c) => '${c['name']}');
    final videos = _maps(sub('videos')['results']).where((v) => v['site'] == 'YouTube').toList();
    int rank(Map<String, dynamic> v) => (v['type'] == 'Trailer' ? 2 : 0) + (v['official'] == true ? 1 : 0);
    videos.sort((a, b) => rank(b).compareTo(rank(a)));
    final logos = _maps(sub('images')['logos']).where((l) => '${l['file_path']}'.endsWith('.png'));
    final logo = logos.where((l) => l['iso_639_1'] == 'ar').firstOrNull ?? logos.firstOrNull;
    final ratings = kind == TitleKind.movie
        ? _maps(sub('release_dates')['results']).where((r) => r['iso_3166_1'] == 'US').expand((r) => _maps(r['release_dates'])).map((r) => '${r['certification'] ?? ''}')
        : _maps(sub('content_ratings')['results']).where((r) => r['iso_3166_1'] == 'US').map((r) => '${r['rating'] ?? ''}');
    return Details(
      plot: plot,
      genres: [for (final g in _maps(j['genres'])) '${g['name']}'],
      director: directors.take(2).join('، '),
      cast: [
        for (final c in _maps(sub('credits')['cast']).take(16))
          Person('${c['name']}', role: '${c['character'] ?? ''}', photo: image(c['profile_path'], 'w185')),
      ],
      trailer: videos.isEmpty ? '' : '${videos.first['key']}',
      backdrop: image(j['backdrop_path'], 'w1280'),
      poster: image(j['poster_path'], 'w500'),
      logo: image(logo?['file_path'], 'w500'),
      minutes: (j['runtime'] as int?) ?? 0,
      year: _yearOf(j),
      rating: (j['vote_average'] as num?)?.toDouble() ?? 0,
      age: ratings.firstWhere((r) => r.isNotEmpty, orElse: () => ''),
      similar: [for (final r in _maps(sub('recommendations')['results'])) _title(kind, r)],
      tmdbId: j['id'] as int?,
    );
  }

  void close() => _http.close();
}
