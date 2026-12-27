import 'dart:isolate';

import 'models.dart';

final _tokens = RegExp(
  r'(?<![a-z0-9])(4k|uhd|2160p|fhd|1080p|hd|720p|sd|576p|480p|hevc|h\.?26[45])(?![a-z0-9])',
  caseSensitive: false,
);
final _noise = RegExp(r'[\s|\[\](){}:_\-.,/\\]+');
const _styled = {'ᵁᴴᴰ': ' UHD', 'ᶠᴴᴰ': ' FHD', 'ᴴᴰ': ' HD', 'ˢᴰ': ' SD', '⁴ᴷ': ' 4K'};

String _plain(String s) {
  _styled.forEach((k, v) => s = s.replaceAll(k, v));
  return s;
}

Quality qualityOf(String name) {
  final found = _tokens.allMatches(_plain(name)).map((m) => m[0]!.toLowerCase()).toSet();
  if (found.any({'4k', 'uhd', '2160p'}.contains)) return Quality.uhd;
  if (found.any({'fhd', '1080p'}.contains)) return Quality.fhd;
  if (found.any({'hd', '720p'}.contains)) return Quality.hd;
  if (found.any({'sd', '576p', '480p'}.contains)) return Quality.sd;
  return Quality.normal;
}

/// The name without quality words, tidy enough to show.
String displayName(String name) {
  final s = _plain(name)
      .replaceAll(_tokens, ' ')
      .replaceAll(RegExp(r'\(\s*\)|\[\s*\]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s|:\-]+|[\s|:\-]+$'), '');
  return s.isEmpty ? name.trim() : s;
}

String normalize(String s) => displayName(s).toLowerCase().replaceAll(_noise, ' ').trim();

/// Groups variants of a channel. Channels only join when their categories also match
/// apart from quality words, so "Sport 1" of two countries stays two channels.
///
/// [clean] drops country marks such as "IT:" from the shown name; [merge] off keeps every variant apart.
List<ChannelGroup> groupChannels(List<Channel> channels, List<Category> categories, {bool clean = true, bool merge = true}) {
  final catKeys = {for (final c in categories) c.id: normalize(c.name)};
  final map = <String, List<ChannelVariant>>{};
  for (final c in channels) {
    final key = '${catKeys[c.categoryId] ?? c.categoryId}/${normalize(c.name)}${merge ? '' : '#${c.id}'}';
    (map[key] ??= []).add(ChannelVariant(c, qualityOf(c.name)));
  }
  return [
    for (final e in map.entries)
      ChannelGroup(
        key: e.key,
        name: _shownName(e.value.first.channel.name, clean),
        logo: e.value.map((v) => v.channel.logo).firstWhere((l) => l.isNotEmpty, orElse: () => ''),
        variants: _bestFirst(e.value),
      ),
  ];
}

String _shownName(String raw, bool clean) {
  if (!clean) return raw.trim();
  final short = displayName(raw).replaceFirst(_prefix, '').trim();
  return short.isEmpty ? displayName(raw) : short;
}

List<ChannelVariant> _bestFirst(List<ChannelVariant> list) {
  final indexed = list.indexed.toList()
    ..sort((a, b) {
      final q = b.$2.quality.index.compareTo(a.$2.quality.index);
      return q != 0 ? q : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

final _year = RegExp(r'[\(\[]?\b(19[2-9]\d|20[0-4]\d)\b[\)\]]?');
final _prefix = RegExp(r'^[A-Z]{2,4}\s*[-|:]\s*');
final _versionWords = RegExp(r'مترجمة|مترجم|مدبلجة|مدبلج|\b(multi|dubbed|subbed|dual audio|bluray|web-?dl|webrip|x26[45])\b',
    caseSensitive: false);

/// Name and year of a movie or series, without quality and language words.
(String, int?) cleanTitle(String raw) {
  var s = displayName(raw.trim().replaceFirst(_prefix, '')).replaceAll(_versionWords, ' ');
  int? year;
  // The last year in the name, unless the name is only that ("1917").
  final m = _year.allMatches(s).lastOrNull;
  if (m != null && s.replaceRange(m.start, m.end, '').replaceAll(_noise, '').isNotEmpty) {
    year = int.parse(m[1]!);
    s = s.replaceRange(m.start, m.end, ' ');
  }
  s = s.replaceAll(RegExp(r'\(\s*\)|\[\s*\]'), ' ').replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceAll(RegExp(r'^[\s|:\-]+|[\s|:\-]+$'), '');
  return (s.isEmpty ? raw.trim() : s, year);
}

String titleKey(TitleKind kind, String name, int? year) => '${kind.name}/${normalize(name)}/${year ?? ''}';

Future<List<ChannelGroup>> groupInBackground(List<Channel> channels, List<Category> categories,
        {bool clean = true, bool merge = true}) =>
    Isolate.run(() => groupChannels(channels, categories, clean: clean, merge: merge));

final _marks = RegExp('[\u064B-\u0652\u0640]');

/// One spelling for letters people mix up, so "احلام" finds "أحلام".
String loose(String s) => s
    .toLowerCase()
    .replaceAll(_marks, '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll('گ', 'ك')
    .replaceAll('چ', 'ج')
    .replaceAll('پ', 'ب');

/// True when [a] becomes [b] with at most [max] letters added, dropped, changed or swapped.
bool nearly(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return false;
  var before = <int>[], row = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final next = List.filled(b.length + 1, i);
    var best = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      var v = row[j - 1] + cost;
      if (row[j] + 1 < v) v = row[j] + 1;
      if (next[j - 1] + 1 < v) v = next[j - 1] + 1;
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] && before[j - 2] + 1 < v) v = before[j - 2] + 1;
      next[j] = v;
      if (v < best) best = v;
    }
    if (best > max) return false;
    before = row;
    row = next;
  }
  return row[b.length] <= max;
}
