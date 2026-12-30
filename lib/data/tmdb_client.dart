import 'dart:convert';

import 'package:http/http.dart' as http;

import 'grouping.dart';
import 'models.dart';
import 'store.dart';

/// Reads titles, artwork, cast and trailers from TMDB. Answers are cached on the device.
class TmdbClient {
  TmdbClient(this.token, this.store, {http.Client? client, this.language = 'ar'}) : _http = client ?? http.Client();
  final String token;
  final Store store;

  /// Language of plots and names: ar or en.
  String language;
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

  Future<Map<String, dynamic>?> _get(String path, Map<String, String> query, Duration maxAge, {bool keep = true, bool strict = false}) async {
    final uri = Uri.https('api.themoviedb.org', '/3$path', query);
    final key = 'tmdb:$uri';
    var body = store.cached(key, maxAge);
    if (body == null) {
      try {
        final res = await _send(uri);
        if (res.statusCode != 200) throw http.ClientException('${res.statusCode}');
        body = utf8.decode(res.bodyBytes);
        if (keep) store.cache(key, body);
      } catch (_) {
        // "Not reached" and "nothing there" are not the same to whoever keeps the answer.
        if (strict) rethrow;
        return null;
      }
    }
    final json = jsonDecode(body);
    return json is Map<String, dynamic> ? json : null;
  }

  /// Asks without keeping the answer, for work that asks thousands of times. Waits when told to slow down.
  Future<Map<String, dynamic>?> ask(String path, Map<String, String> query) async {
    for (var i = 0;; i++) {
      final res = await _send(Uri.https('api.themoviedb.org', '/3$path', query));
      if (res.statusCode == 404) return null;
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes));
        return json is Map<String, dynamic> ? json : null;
      }
      if (i > 4 || (res.statusCode != 429 && res.statusCode < 500)) throw http.ClientException('${res.statusCode}');
      await Future<void>.delayed(Duration(seconds: int.tryParse(res.headers['retry-after'] ?? '') ?? 1 + i * 2));
    }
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
      votes: (r['vote_count'] as num?)?.toInt() ?? 0,
    );
  }

  /// Well rated titles many people have seen, the most seen first. [filters] are TMDB's own words.
  Future<List<Title>> discover(TitleKind kind, Map<String, String> filters, {required int page}) async {
    final json = await _get('/discover/${_type(kind)}', {
      'language': 'en',
      'include_adult': 'false',
      'sort_by': 'vote_count.desc',
      ...filters,
      'page': '$page',
    }, const Duration(days: 3));
    return [for (final r in _maps(json?['results'])) _title(kind, r)];
  }

  /// The number TMDB keeps a subject under, such as "heist". Null when it could not be asked.
  Future<int?> keyword(String name) async {
    final json = await _get('/search/keyword', {'query': name}, const Duration(days: 60));
    for (final r in _maps(json?['results'])) {
      if ('${r['name']}'.toLowerCase() == name) return r['id'] as int?;
    }
    return null;
  }

  Future<List<Title>> trending(TitleKind kind) async {
    final json = await _get('/trending/${_type(kind)}/week', {'language': 'en'}, const Duration(hours: 12));
    return [for (final r in _maps(json?['results'])) _title(kind, r)];
  }

  /// IMDb's number for a title, or 0 when TMDB has none.
  Future<int> imdbNumber(TitleKind kind, int id) async {
    final json = await _get('/${_type(kind)}/$id/external_ids', const {}, const Duration(days: 30), keep: false, strict: true);
    return int.tryParse('${json?['imdb_id'] ?? ''}'.replaceFirst('tt', '')) ?? 0;
  }

  /// Only a sure match counts: the same name, and a year at most one apart.
  /// Without [keep] the pages are not stored, and a failed connection is an error.
  Future<int?> find(Title t, {bool keep = true}) async {
    if (t.tmdbId != null) return t.tmdbId;
    final want = normalize(t.name);
    for (final lang in const ['en', 'ar']) {
      final json = await _get('/search/${_type(t.kind)}', {'query': t.name, 'language': lang}, const Duration(days: 30), keep: keep, strict: !keep);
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

  /// Every name a title goes by: its own, the English and the Arabic one, and the others people use.
  Future<List<String>> names(TitleKind kind, int id) async {
    final j = await _get('/${_type(kind)}/$id', const {'language': 'en', 'append_to_response': 'alternative_titles,translations'}, const Duration(days: 7));
    if (j == null) return const [];
    Map<String, dynamic> sub(Object? v) => v is Map<String, dynamic> ? v : const {};
    final others = sub(j['alternative_titles']);
    return {
      for (final n in [j['title'], j['name'], j['original_title'], j['original_name']]) '${n ?? ''}'.trim(),
      for (final t in _maps(sub(j['translations'])['translations']))
        if (const {'ar', 'en', 'tr'}.contains(t['iso_639_1'])) '${sub(t['data'])['title'] ?? sub(t['data'])['name'] ?? ''}'.trim(),
      for (final t in _maps(others['titles'] ?? others['results'])) '${t['title'] ?? ''}'.trim(),
    }.where((n) => n.isNotEmpty).take(60).toList();
  }

  Future<Details?> details(TitleKind kind, int id) async {
    final movie = kind == TitleKind.movie;
    final j = await _get('/${_type(kind)}/$id', {
      'language': language,
      'append_to_response': 'credits,videos,images,recommendations,translations,${movie ? 'release_dates' : 'content_ratings'}',
      'include_image_language': 'ar,en,null',
      'include_video_language': 'ar,en',
    }, const Duration(days: 14));
    return j == null ? null : parseDetails(kind, j);
  }

  static const _clipTypes = {
    'Trailer': 'تريلر', 'Teaser': 'برومو', 'Clip': 'مشهد', 'Featurette': 'لقاء', 'Behind the Scenes': 'كواليس', //
  };
  static const _languages = {
    'ar': 'العربية', 'en': 'الإنكليزية', 'tr': 'التركية', 'ko': 'الكورية', 'ja': 'اليابانية', 'hi': 'الهندية',
    'fr': 'الفرنسية', 'es': 'الإسبانية', 'de': 'الألمانية', 'it': 'الإيطالية', 'fa': 'الفارسية', 'zh': 'الصينية',
    'ru': 'الروسية', 'ku': 'الكردية', 'pt': 'البرتغالية',
  };
  static const _statuses = {
    'Released': 'نازل', 'Returning Series': 'مستمر', 'Ended': 'منتهي', 'Canceled': 'ملغي', 'In Production': 'قيد الإنتاج',
    'Post Production': 'قريباً',
  };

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
        ? crew.where((c) => c['job'] == 'Director').toList()
        : _maps(j['created_by']);
    final videos = _maps(sub('videos')['results']).where((v) => v['site'] == 'YouTube').toList();
    int rank(Map<String, dynamic> v) => (v['type'] == 'Trailer' ? 2 : 0) + (v['official'] == true ? 1 : 0);
    videos.sort((a, b) => rank(b).compareTo(rank(a)));
    final logos = _maps(sub('images')['logos']).where((l) => '${l['file_path']}'.endsWith('.png'));
    final logo = logos.where((l) => l['iso_639_1'] == 'ar').firstOrNull ?? logos.firstOrNull;
    final tall = _maps(sub('images')['posters']).where((p) => p['iso_639_1'] == null).firstOrNull;
    final ratings = kind == TitleKind.movie
        ? _maps(sub('release_dates')['results']).where((r) => r['iso_3166_1'] == 'US').expand((r) => _maps(r['release_dates'])).map((r) => '${r['certification'] ?? ''}')
        : _maps(sub('content_ratings')['results']).where((r) => r['iso_3166_1'] == 'US').map((r) => '${r['rating'] ?? ''}');
    final when = DateTime.tryParse('${j['release_date'] ?? j['first_air_date'] ?? ''}');
    return Details(
      clips: [
        for (final v in videos.take(8)) ClipInfo('${v['key']}', '${v['name'] ?? ''}', _clipTypes['${v['type']}'] ?? 'مقطع'),
      ],
      language: _languages['${j['original_language']}'] ?? '${j['original_language'] ?? ''}',
      released: when == null ? '' : '${when.day}/${when.month}/${when.year}',
      status: _statuses['${j['status']}'] ?? '',
      plot: plot,
      genres: [for (final g in _maps(j['genres'])) '${g['name']}'],
      director: directors.take(2).map((c) => '${c['name']}').join('، '),
      crew: [
        for (final c in directors.take(3))
          Person('${c['name']}',
              id: c['id'] as int?,
              role: kind == TitleKind.movie ? 'المخرج' : 'صانع المسلسل',
              photo: image(c['profile_path'], 'w185')),
      ],
      cast: [
        for (final c in _maps(sub('credits')['cast']).take(20))
          Person('${c['name']}',
              id: c['id'] as int?, role: '${c['character'] ?? ''}', photo: image(c['profile_path'], 'w185')),
      ],
      trailer: videos.isEmpty ? '' : '${videos.first['key']}',
      backdrop: image(j['backdrop_path'], 'w1280'),
      poster: image(j['poster_path'], 'w500'),
      logo: image(logo?['file_path'], 'w500'),
      tall: image(tall?['file_path'], 'w780'),
      minutes: (j['runtime'] as int?) ?? 0,
      year: _yearOf(j),
      rating: (j['vote_average'] as num?)?.toDouble() ?? 0,
      age: ratings.firstWhere((r) => r.isNotEmpty, orElse: () => ''),
      similar: [for (final r in _maps(sub('recommendations')['results'])) _title(kind, r)],
      tmdbId: j['id'] as int?,
      originalName: '${j['original_title'] ?? j['original_name'] ?? ''}',
    );
  }

  // People

  Future<List<Person>> searchPeople(String text) async {
    final json = await _get('/search/person', {'query': text, 'language': language}, const Duration(days: 7));
    final found = _maps(json?['results'])
        .where((r) => r['known_for_department'] == 'Acting' || r['known_for_department'] == 'Directing')
        .toList()
      ..sort((a, b) => _num(b['popularity']).compareTo(_num(a['popularity'])));
    return [
      for (final r in found.take(12))
        Person('${r['name']}',
            id: r['id'] as int?,
            role: r['known_for_department'] == 'Directing' ? 'مخرج' : 'ممثل',
            photo: image(r['profile_path'], 'w185')),
    ];
  }

  /// Titles by name, in any language TMDB knows them in.
  Future<List<Title>> searchTitles(TitleKind kind, String text) async {
    final json = await _get('/search/${_type(kind)}', {'query': text, 'language': language}, const Duration(days: 3));
    return [for (final r in _maps(json?['results'])) _title(kind, r)];
  }

  static double _num(Object? v) => v is num ? v.toDouble() : 0;

  Future<PersonInfo?> person(int id) async {
    final j = await _get('/person/$id', {
      'language': language,
      'append_to_response': 'combined_credits,translations',
    }, const Duration(days: 5));
    return j == null ? null : parsePerson(j);
  }

  static PersonInfo parsePerson(Map<String, dynamic> j) {
    var about = '${j['biography'] ?? ''}';
    if (about.isEmpty && j['translations'] is Map) {
      final en = _maps((j['translations'] as Map)['translations']).where((t) => t['iso_639_1'] == 'en').firstOrNull;
      final data = en?['data'];
      if (data is Map) about = '${data['biography'] ?? ''}';
    }
    final credits = j['combined_credits'] is Map ? j['combined_credits'] as Map : const <String, Object>{};
    final works = <String, Work>{};
    void add(Map<String, dynamic> r, {required bool acted}) {
      final kind = r['media_type'] == 'tv' ? TitleKind.series : TitleKind.movie;
      // Talk shows and news list everyone who ever sat on the sofa.
      final genres = r['genre_ids'];
      if (acted && genres is List && (genres.contains(10767) || genres.contains(10763))) return;
      final old = works['${kind.name}${r['id']}'];
      works['${kind.name}${r['id']}'] = Work(
        old?.title ?? _title(kind, r),
        acted: acted || (old?.acted ?? false),
        directed: !acted || (old?.directed ?? false),
        popularity: _num(r['vote_count']),
        role: acted ? '${r['character'] ?? ''}' : old?.role ?? '',
      );
    }

    for (final r in _maps(credits['cast'])) {
      add(r, acted: true);
    }
    for (final r in _maps(credits['crew'])) {
      if (r['job'] == 'Director' || r['job'] == 'Creator') add(r, acted: false);
    }
    return PersonInfo(
      id: j['id'] as int,
      name: '${j['name'] ?? ''}',
      photo: image(j['profile_path'], 'h632'),
      about: about,
      born: DateTime.tryParse('${j['birthday'] ?? ''}'),
      died: DateTime.tryParse('${j['deathday'] ?? ''}'),
      place: '${j['place_of_birth'] ?? ''}',
      works: works.values.toList()..sort((a, b) => b.popularity.compareTo(a.popularity)),
    );
  }

  void close() => _http.close();
}
