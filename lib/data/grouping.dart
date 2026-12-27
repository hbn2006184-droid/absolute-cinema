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
List<ChannelGroup> groupChannels(List<Channel> channels, List<Category> categories) {
  final catKeys = {for (final c in categories) c.id: normalize(c.name)};
  final map = <String, List<ChannelVariant>>{};
  for (final c in channels) {
    final key = '${catKeys[c.categoryId] ?? c.categoryId}/${normalize(c.name)}';
    (map[key] ??= []).add(ChannelVariant(c, qualityOf(c.name)));
  }
  return [
    for (final e in map.entries)
      ChannelGroup(
        key: e.key,
        name: displayName(e.value.first.channel.name),
        logo: e.value.map((v) => v.channel.logo).firstWhere((l) => l.isNotEmpty, orElse: () => ''),
        variants: _bestFirst(e.value),
      ),
  ];
}

List<ChannelVariant> _bestFirst(List<ChannelVariant> list) {
  final indexed = list.indexed.toList()
    ..sort((a, b) {
      final q = b.$2.quality.index.compareTo(a.$2.quality.index);
      return q != 0 ? q : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
