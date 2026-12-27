import 'dart:convert';

import 'package:http/http.dart' as http;

class FoundSubtitle {
  const FoundSubtitle({required this.fileId, required this.name, required this.language, this.downloads = 0});
  final int fileId, downloads;
  final String name, language;
}

/// Carries only a message for the viewer.
class SubtitlesException implements Exception {
  const SubtitlesException(this.message);
  final String message;
}

/// Looks up subtitles on OpenSubtitles.com with the viewer's own key.
class SubtitlesClient {
  SubtitlesClient(this.key, {http.Client? client}) : _http = client ?? http.Client();
  final String key;
  final http.Client _http;
  static const _host = 'api.opensubtitles.com';

  Map<String, String> get _headers => {
        'Api-Key': key,
        'User-Agent': 'AbsoluteCinema v0.3',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  Future<Map<String, dynamic>> _read(Future<http.Response> call) async {
    final http.Response res;
    try {
      res = await call.timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const SubtitlesException('ما كدرنا نوصل لـ OpenSubtitles، تأكد من النت');
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const SubtitlesException('OpenSubtitles رفض المفتاح، تأكد منه بالإعدادات');
    }
    if (res.statusCode == 406 || res.statusCode == 429) {
      throw const SubtitlesException('خلص عدد الترجمات المسموح اليوم');
    }
    if (res.statusCode != 200) throw const SubtitlesException('OpenSubtitles ما رد زين، جرب بعد شوية');
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      // Falls through to the message below.
    }
    throw const SubtitlesException('OpenSubtitles ما رد زين، جرب بعد شوية');
  }

  Future<List<FoundSubtitle>> find(
      {required String language, required String name, int? tmdbId, int? season, int? episode}) async {
    // Parameters in alphabetical order: the service redirects anything else.
    final query = {
      if (episode != null) 'episode_number': '$episode',
      'languages': language,
      if (tmdbId == null) 'query': name.toLowerCase(),
      if (season != null) 'season_number': '$season',
      if (tmdbId != null) (season == null ? 'tmdb_id' : 'parent_tmdb_id'): '$tmdbId',
    };
    final sorted = {for (final k in query.keys.toList()..sort()) k: query[k]!};
    final json = await _read(_http.get(Uri.https(_host, '/api/v1/subtitles', sorted), headers: _headers));
    return parse(json);
  }

  static List<FoundSubtitle> parse(Map<String, dynamic> json) {
    final out = <FoundSubtitle>[];
    for (final r in (json['data'] is List ? json['data'] as List : const <Object>[]).whereType<Map<String, dynamic>>()) {
      final a = r['attributes'];
      if (a is! Map<String, dynamic>) continue;
      final files = a['files'];
      final file = files is List ? files.whereType<Map<String, dynamic>>().firstOrNull : null;
      final id = file?['file_id'];
      if (id is! int) continue;
      out.add(FoundSubtitle(
          fileId: id,
          name: '${a['release'] ?? file!['file_name'] ?? ''}',
          language: '${a['language'] ?? ''}',
          downloads: (a['download_count'] as num?)?.toInt() ?? 0));
    }
    return out..sort((a, b) => b.downloads.compareTo(a.downloads));
  }

  /// The subtitle file's text.
  Future<String> download(FoundSubtitle s) async {
    final json = await _read(_http.post(Uri.https(_host, '/api/v1/download'),
        headers: _headers, body: jsonEncode({'file_id': s.fileId, 'sub_format': 'srt'})));
    final link = Uri.tryParse('${json['link'] ?? ''}');
    if (link == null || link.scheme != 'https') throw const SubtitlesException('ما كدرنا ننزل هاي الترجمة');
    try {
      final res = await _http.get(link).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (_) {
      // Falls through to the message below.
    }
    throw const SubtitlesException('ما كدرنا ننزل هاي الترجمة');
  }

  void close() => _http.close();
}
