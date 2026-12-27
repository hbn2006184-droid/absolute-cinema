import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import 'grouping.dart';
import 'models.dart';

enum XtreamProblem {
  badAddress('عنوان السيرفر مو صحيح'),
  badLogin('اليوزر أو الباسورد غلط'),
  expired('الاشتراك منتهي أو موقوف'),
  unreachable('ما كدرنا نوصل للسيرفر، تأكد من النت والعنوان'),
  badReply('السيرفر رد بشي غير متوقع، جرب بعد شوية');

  const XtreamProblem(this.message);
  final String message;
}

/// Carries no address or login, so it is safe to show or log.
class XtreamException implements Exception {
  const XtreamException(this.problem);
  final XtreamProblem problem;
  @override
  String toString() => problem.message;
}

String _s(Object? v) => v == null ? '' : '$v'.trim();
int? _i(Object? v) => int.tryParse(_s(v));
double _d(Object? v) => double.tryParse(_s(v)) ?? 0;
String _url(Object? v) => _s(v).startsWith('http') ? _s(v) : '';

/// Accepts "host:port", a full address, or a pasted playlist link that holds the login.
XtreamLogin parseLogin(String server, String username, String password) {
  var text = server.trim();
  if (text.isEmpty) throw const XtreamException(XtreamProblem.badAddress);
  if (!text.contains('://')) text = 'http://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty || !{'http', 'https'}.contains(uri.scheme)) {
    throw const XtreamException(XtreamProblem.badAddress);
  }
  final q = uri.queryParameters;
  final path = uri.pathSegments.where((s) => s.isNotEmpty && !s.endsWith('.php')).join('/');
  return XtreamLogin(
    server: Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: path),
    username: username.trim().isNotEmpty ? username.trim() : (q['username'] ?? ''),
    password: password.isNotEmpty ? password : (q['password'] ?? ''),
  );
}

List<Map<String, dynamic>> _rows(String body) {
  final json = jsonDecode(body);
  if (json is List) return json.whereType<Map<String, dynamic>>().toList();
  if (json is Map) return json.values.whereType<Map<String, dynamic>>().toList();
  return const [];
}

List<Category> parseCategories(String body) => [
      for (final r in _rows(body))
        if (_s(r['category_id']).isNotEmpty) Category(_s(r['category_id']), _s(r['category_name'])),
    ];

List<Channel> parseChannels(String body) => [
      for (final r in _rows(body))
        if (_s(r['stream_id']).isNotEmpty && _s(r['name']).isNotEmpty)
          Channel(
            id: _s(r['stream_id']),
            name: _s(r['name']),
            categoryId: _s(r['category_id']),
            logo: _url(r['stream_icon']),
            added: _i(r['added']) ?? 0,
          ),
    ];

String _title(Object? v) {
  try {
    return utf8.decode(base64.decode(base64.normalize(_s(v)))).trim();
  } catch (_) {
    return _s(v);
  }
}

List<Programme> parseProgrammes(String body) {
  final json = jsonDecode(body);
  final list = json is Map ? json['epg_listings'] : null;
  if (list is! List) return const [];
  return [
    for (final r in list.whereType<Map<String, dynamic>>())
      if (_i(r['start_timestamp']) case final start?)
        if (_i(r['stop_timestamp']) case final stop?)
          Programme(_title(r['title']), DateTime.fromMillisecondsSinceEpoch(start * 1000),
              DateTime.fromMillisecondsSinceEpoch(stop * 1000)),
  ];
}

Title _titleRow(TitleKind kind, Map<String, dynamic> r) {
  final raw = _s(r['name']).isNotEmpty ? _s(r['name']) : _s(r['title']);
  final (name, inName) = cleanTitle(raw);
  final date = _s(r['releaseDate']).isNotEmpty ? _s(r['releaseDate']) : _s(r['release_date']);
  final year = inName ?? _i(r['year']) ?? (date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null);
  final tmdb = _i(r['tmdb']) ?? _i(r['tmdb_id']);
  return Title(
    kind: kind,
    id: _s(kind == TitleKind.movie ? r['stream_id'] : r['series_id']),
    key: titleKey(kind, name, year),
    name: name,
    rawName: raw,
    poster: _url(kind == TitleKind.movie ? r['stream_icon'] : r['cover']),
    rating: _d(r['rating']),
    year: year,
    categoryId: _s(r['category_id']),
    added: _i(kind == TitleKind.movie ? r['added'] : r['last_modified']) ?? 0,
    genre: _s(r['genre']),
    tmdbId: tmdb == 0 ? null : tmdb,
    ext: _s(r['container_extension']).isEmpty ? 'mp4' : _s(r['container_extension']),
  );
}

List<Title> parseMovies(String body) =>
    [for (final r in _rows(body)) _titleRow(TitleKind.movie, r)].where((t) => t.id.isNotEmpty && t.name.isNotEmpty).toList();
List<Title> parseSeries(String body) =>
    [for (final r in _rows(body)) _titleRow(TitleKind.series, r)].where((t) => t.id.isNotEmpty && t.name.isNotEmpty).toList();

List<String> _names(Object? v) =>
    _s(v).split(RegExp(r'[,،/|]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

String youtubeId(String v) =>
    RegExp(r'(?:v=|youtu\.be/|embed/)([\w-]{11})').firstMatch(v)?[1] ?? (RegExp(r'^[\w-]{11}$').hasMatch(v) ? v : '');

Details parseDetails(String body) {
  final json = jsonDecode(body);
  if (json is! Map) return const Details();
  final info = json['info'] is Map ? json['info'] as Map : const <String, dynamic>{};
  final back = info['backdrop_path'];
  final date = [info['releasedate'], info['releaseDate'], info['release_date']].map(_s).firstWhere((e) => e.length >= 4, orElse: () => '');
  final raw = json['episodes'];
  final lists = raw is Map ? raw.values : raw is List ? raw : const <Object>[];
  final episodes = <Episode>[
    for (final list in lists.whereType<List<dynamic>>())
      for (final e in list.whereType<Map<String, dynamic>>())
        if (_s(e['id']).isNotEmpty)
          Episode(
            id: _s(e['id']),
            season: _i(e['season']) ?? 1,
            number: _i(e['episode_num']) ?? 0,
            title: _s(e['title']),
            ext: _s(e['container_extension']).isEmpty ? 'mp4' : _s(e['container_extension']),
            image: e['info'] is Map ? _url((e['info'] as Map)['movie_image']) : '',
            plot: e['info'] is Map ? _s((e['info'] as Map)['plot']) : '',
            seconds: e['info'] is Map ? _i((e['info'] as Map)['duration_secs']) ?? 0 : 0,
          ),
  ]..sort((a, b) => a.season != b.season ? a.season.compareTo(b.season) : a.number.compareTo(b.number));
  return Details(
    plot: _s(info['plot']).isNotEmpty ? _s(info['plot']) : _s(info['description']),
    genres: _names(info['genre']),
    director: _s(info['director']),
    crew: [for (final n in _names(info['director']).take(3)) Person(n, role: 'المخرج')],
    cast: [for (final n in _names(_s(info['cast']).isNotEmpty ? info['cast'] : info['actors']).take(14)) Person(n)],
    trailer: youtubeId(_s(info['youtube_trailer'])),
    backdrop: back is List && back.isNotEmpty ? _url(back.first) : _url(back),
    poster: [info['cover_big'], info['movie_image'], info['cover']].map(_url).firstWhere((e) => e.isNotEmpty, orElse: () => ''),
    minutes: (_i(info['duration_secs']) ?? 0) ~/ 60,
    year: date.isEmpty ? null : int.tryParse(date.substring(0, 4)),
    rating: _d(info['rating']),
    episodes: episodes,
    tmdbId: switch (_i(info['tmdb_id']) ?? _i(info['tmdb'])) { null || 0 => null, final v => v },
  );
}

// Top level, so the work sent to the background holds nothing but the text.
Future<T> _inBackground<T>(String text, T Function(String) parser) => Isolate.run(() => parser(text));

/// Reads part of [uri] and returns bits per second, or null when it can't be read.
/// The address is never put in an error, since it can hold the login.
Future<double?> measureSpeed(http.Client client, Uri uri, Map<String, String> headers) async {
  try {
    final req = http.Request('GET', uri)..headers.addAll({...headers, 'Range': 'bytes=0-25000000'});
    final res = await client.send(req).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200 && res.statusCode != 206) return null;
    final clock = Stopwatch()..start();
    var bytes = 0;
    await for (final part in res.stream.timeout(const Duration(seconds: 6))) {
      bytes += part.length;
      if (clock.elapsedMilliseconds > 5000 || bytes > 25000000) break;
    }
    final ms = clock.elapsedMilliseconds;
    return bytes < 50000 || ms < 1 ? null : bytes * 8000 / ms;
  } catch (_) {
    return null;
  }
}

class XtreamClient {
  XtreamClient(this.login, {http.Client? client}) : _http = client ?? http.Client();
  final XtreamLogin login;
  final http.Client _http;
  static const userAgent = 'AbsoluteCinema/0.1';

  Uri _uri(List<String> path, [Map<String, String>? query]) => login.server.replace(
      pathSegments: [...login.server.pathSegments.where((s) => s.isNotEmpty), ...path], queryParameters: query);

  Uri liveUrl(String id) => _uri(['live', login.username, login.password, '$id.ts']);

  Future<String> _get(String? action, [Map<String, String> extra = const {}]) async {
    final uri = _uri(['player_api.php'], {
      'username': login.username,
      'password': login.password,
      if (action != null) 'action': action,
      ...extra,
    });
    final http.Response res;
    try {
      res = await _http.get(uri, headers: {'User-Agent': userAgent}).timeout(const Duration(seconds: 45));
    } catch (_) {
      // The original error can contain the address with the password in it.
      throw const XtreamException(XtreamProblem.unreachable);
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw const XtreamException(XtreamProblem.badLogin);
    if (res.statusCode != 200) throw const XtreamException(XtreamProblem.badReply);
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  Future<AccountInfo> signIn() async {
    final body = await _get(null);
    final Object? info;
    try {
      final json = jsonDecode(body);
      info = json is Map ? json['user_info'] : null;
    } on FormatException {
      throw const XtreamException(XtreamProblem.badReply);
    }
    if (info is! Map) throw const XtreamException(XtreamProblem.badReply);
    if (_s(info['auth']) != '1') throw const XtreamException(XtreamProblem.badLogin);
    final status = _s(info['status']).toLowerCase();
    if (status.isNotEmpty && status != 'active') throw const XtreamException(XtreamProblem.expired);
    final until = _i(info['exp_date']);
    return AccountInfo(
      expires: until == null || until == 0 ? null : DateTime.fromMillisecondsSinceEpoch(until * 1000),
      maxConnections: _i(info['max_connections']) ?? 0,
      activeConnections: _i(info['active_cons']) ?? 0,
    );
  }

  Future<T> _parse<T>(Future<String> body, T Function(String) parser) async {
    final text = await body;
    try {
      return await _inBackground(text, parser);
    } catch (_) {
      throw const XtreamException(XtreamProblem.badReply);
    }
  }

  Future<List<Category>> categories() => _parse(_get('get_live_categories'), parseCategories);
  Future<List<Channel>> channels() => _parse(_get('get_live_streams'), parseChannels);

  Future<List<Category>> titleCategories(TitleKind k) =>
      _parse(_get(k == TitleKind.movie ? 'get_vod_categories' : 'get_series_categories'), parseCategories);
  Future<List<Title>> titles(TitleKind k) => k == TitleKind.movie
      ? _parse(_get('get_vod_streams'), parseMovies)
      : _parse(_get('get_series'), parseSeries);
  Future<Details> details(Title t) => _parse(
      t.kind == TitleKind.movie
          ? _get('get_vod_info', {'vod_id': t.id})
          : _get('get_series_info', {'series_id': t.id}),
      parseDetails);

  Uri movieUrl(Title t) => _uri(['movie', login.username, login.password, '${t.id}.${t.ext}']);
  Uri episodeUrl(Episode e) => _uri(['series', login.username, login.password, '${e.id}.${e.ext}']);

  Future<List<Programme>> shortGuide(String id) async {
    try {
      return parseProgrammes(await _get('get_short_epg', {'stream_id': id, 'limit': '6'}));
    } on FormatException {
      return const [];
    }
  }

  /// Bits per second the source sends a file at, measured over a few seconds.
  Future<double?> fileSpeed(Title movie) => measureSpeed(_http, movieUrl(movie), {'User-Agent': userAgent});

  void close() => _http.close();
}
