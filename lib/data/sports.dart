import 'grouping.dart';
import 'models.dart';

/// Which sports channel a name from the source stands for, such as "bein:1" or "bein:max2".
/// Sources write the same channel in many ways, so the name is read piece by piece: network, kind, number.
class SportsChannel {
  const SportsChannel(this.id, {this.sure = true});
  final String id;

  /// False when nothing says it is the Arabic one, only that nothing says otherwise.
  final bool sure;
  @override
  bool operator ==(Object other) => other is SportsChannel && other.id == id && other.sure == sure;
  @override
  int get hashCode => Object.hash(id, sure);
  @override
  String toString() => 'SportsChannel($id, sure: $sure)';
}

const _digits = {'٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9'};
const _small = {'⁰': '0', '¹': '1', '²': '2', '³': '3', '⁴': '4', '⁵': '5', '⁶': '6', '⁷': '7', '⁸': '8', '⁹': '9'};

/// Words that say a channel belongs to another country's network.
final _foreign = RegExp(
    r'(?<![a-z])(tr|turk|turkey|turkiye|türk\w*|tur|fr|france|french|francais|français|us|usa|america\w*|au|aus|australia\w*|nz|es|spain|espana|españa|spanish|ca|canada|id|indonesia|my|malaysia|th|thailand|ph|philippines|hk|sg|asia|uk|de|pt|br|in|india|pk)(?![a-z])|تركي|فرنس|اسبان|إسبان|امريك|أمريك|استرال|أسترال',
    caseSensitive: false);
final _arabic = RegExp(r'(?<![a-z])(ar|ara|arab|arabic|arabia|mena|qa|qatar|ksa|uae|me)(?![a-z])|عرب|قطر|الشرق', caseSensitive: false);

/// Quality, coding and seller's words that say nothing about which channel it is.
final _dust = RegExp(
    r'(?<![a-z0-9])(4k|8k|uhd|fhd|qhd|hdr\d*|hd|sd|lq|hq|low|raw|hevc|avc|h ?26[45]|x26[45]|\d{3,4}p|\d{2} ?fps|vip|premium|plus|ultra|dolby|atmos|backup|bk|server|srv|test|new|tv|channel|live|no ?buffer|multi ?audio|dd)(?![a-z0-9])',
    caseSensitive: false);

String _simple(String s) {
  final out = StringBuffer();
  for (final c in s.split('')) {
    out.write(_digits[c] ?? _small[c] ?? c);
  }
  return loose(out.toString()).replaceAll(RegExp(r'[^a-z0-9ء-ي\u00c0-\u024f]+'), ' ').trim();
}

/// Null when the name is not one of the channels that show matches here.
SportsChannel? sportsChannel(String name, {String category = ''}) {
  // Small letters above the line are marks of quality, and come off with the rest.
  var s = ' ${_simple(displayName(name))} ';
  final bein = RegExp(r'(?<![a-z])be ?in(?![a-z])|(?<![a-z])bein(?=sports?|max|e?xtra)|بي ?[اإ]?[يا]?ن');
  final thmanyah = RegExp(r'thm?ann?[iy]y?ah?|tham[ai]n[iy]+a?h?|ثمانيه');
  final where = _simple(category);
  final String network;
  if (bein.hasMatch(s)) {
    network = 'bein';
  } else if (thmanyah.hasMatch(s)) {
    network = 'thmanyah';
  } else {
    return null;
  }
  s = s.replaceFirst(network == 'bein' ? bein : thmanyah, ' ');
  final arabic = _arabic.hasMatch(s) || _arabic.hasMatch(where);
  // "HD1" is a number glued to a quality.
  s = s.replaceAllMapped(RegExp(r'(?<![a-z0-9])(hd|fhd|sd|uhd)(\d{1,2})(?!\d)'), (m) => ' ${m[2]} ');
  if (network == 'thmanyah') {
    final n = RegExp(r'(?<!\d)([1-9])(?!\d)').firstMatch(s.replaceAll(_dust, ' '));
    return n == null ? null : SportsChannel('thmanyah:${n[1]}');
  }

  final english = RegExp(r'(?<![a-z])(en|eng|english)(?![a-z])|انكليزي|انجليزي').hasMatch(s);
  final others = s.replaceAll(RegExp(r'(?<![a-z])(en|eng|english)(?![a-z])'), ' ');
  if (_foreign.hasMatch(others) || (_foreign.hasMatch(where) && !_arabic.hasMatch(where))) return null;
  if (RegExp(r'(?<![a-z])(news|movies?|series|drama|junior|gourmet|box|kids|afc|nba|ucl|event|ppv|connect|extra time)(?![a-z])|اخبار|افلام|مسلسل|اطفال').hasMatch(s)) {
    return null;
  }
  final max = RegExp(r'(?<![a-z])max(?![a-z])|ماكس').hasMatch(s);
  final xtra = RegExp(r'(?<![a-z])e?xtra(?![a-z])|اكسترا').hasMatch(s);
  final four = qualityOf(name) == Quality.uhd;
  final rest = s
      .replaceAll(RegExp(r'(max|xtra|extra|en|eng|english)(\d)'), r' ')
      .replaceAll(RegExp(r'(?<![a-z])(sports?|sport\w?|max|e?xtra)(?![a-z0-9])'), ' ')
      .replaceAll(_dust, ' ');
  // The number may be glued to the word before it: "sports1", "max2".
  final n = RegExp(r'(?:(?<=sports)|(?<=sport)|(?<=max)|(?<=xtra)|(?<=extra)|(?<=en)|(?<![a-z0-9]))([1-9])(?!\d)')
      .firstMatch(s.replaceAll(_dust, ' '));
  if (n == null) {
    // The one that carries only the biggest match has no number.
    final bare = rest.replaceAll(RegExp(r'(?<![a-z])(ar|ara|arab|arabic|mena|qa|qatar)(?![a-z])|سبورتس?|[^a-zء-ي0-9]'), '');
    return four && !max && !xtra && !english && bare.isEmpty ? SportsChannel('bein:4k', sure: arabic) : null;
  }
  final kind = max ? 'max' : xtra ? 'xtra' : english ? 'en' : '';
  return SportsChannel('bein:$kind${n[1]}', sure: arabic || kind.isNotEmpty);
}

/// The channels of the source by what they show, best first: surely Arabic before unsure, then by quality.
Map<String, List<ChannelGroup>> sportsIn(List<ChannelGroup> groups, Map<String, String> categoryNames) {
  final found = <String, List<(ChannelGroup, bool)>>{};
  for (final g in groups) {
    if (g.variants.isEmpty) continue;
    final c = g.variants.first.channel;
    final hit = sportsChannel(c.name, category: categoryNames[c.categoryId] ?? '');
    if (hit != null) (found[hit.id] ??= []).add((g, hit.sure));
  }
  int best(ChannelGroup g) => g.variants.first.quality.index;
  return {
    for (final e in found.entries)
      e.key: [
        for (final (g, _) in e.value.toList()
          ..sort((a, b) => a.$2 != b.$2 ? (a.$2 ? -1 : 1) : best(b.$1).compareTo(best(a.$1))))
          g,
      ],
  };
}
