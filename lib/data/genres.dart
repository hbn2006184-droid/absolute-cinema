import 'grouping.dart';
import 'models.dart';

class Genre {
  const Genre(this.name, this.pattern);
  final String name, pattern;
  bool matches(String text) => RegExp(pattern, caseSensitive: false).hasMatch(text);
}

const genres = [
  Genre('أكشن', r'action|أكشن|اكشن|حركة'),
  Genre('كوميدي', r'comedy|كوميد|ضحك|مضحك'),
  Genre('رعب', r'horror|رعب|مخيف'),
  Genre('دراما', r'drama|دراما'),
  Genre('رومانسي', r'romance|رومانس'),
  Genre('جريمة', r'crime|جريمة|بوليس'),
  Genre('إثارة', r'thriller|إثارة|اثارة|تشويق|غموض|mystery'),
  Genre('خيال علمي', r'sci-?fi|science fiction|خيال'),
  Genre('مغامرة', r'adventure|مغامر'),
  Genre('فانتازيا', r'fantasy|فانتازي'),
  Genre('عائلي', r'family|عائل|أطفال|اطفال|kids'),
  Genre('أنمي وكارتون', r'animation|anime|أنمي|انمي|كرتون|كارتون|رسوم'),
  Genre('وثائقي', r'documentary|وثائق'),
];

final _fresh = RegExp(r'(?<!\S)(جديد|جديدة|الجديد|احدث|أحدث|new)(?!\S)', caseSensitive: false);
final _sub = RegExp(r'(?<!\S)(مترجم|مترجمة)(?!\S)');
final _dub = RegExp(r'(?<!\S)(مدبلج|مدبلجة)(?!\S)');
final _movie = RegExp(r'(?<!\S)(فلم|فيلم|افلام|أفلام|movie)(?!\S)', caseSensitive: false);
final _series = RegExp(r'(?<!\S)(مسلسل|مسلسلات|series)(?!\S)', caseSensitive: false);

/// A search in plain words: "فلم رعب جديد مترجم" becomes kind, genre, order and language.
class SmartQuery {
  SmartQuery(String text) {
    var rest = ' $text ';
    bool take(RegExp r) {
      final hit = r.hasMatch(rest);
      rest = rest.replaceAll(r, ' ');
      return hit;
    }

    fresh = take(_fresh);
    subtitled = take(_sub);
    dubbed = take(_dub);
    kind = take(_movie) ? TitleKind.movie : take(_series) ? TitleKind.series : null;
    final left = <String>[];
    for (final w in rest.split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      final g = genres.where((g) => RegExp('^(?:ال)?(?:${g.pattern})(?:ي|ية|ة)?\$', caseSensitive: false).hasMatch(w)).firstOrNull;
      if (g != null && genre == null) {
        genre = g;
      } else {
        left.add(w);
      }
    }
    words = loose(normalize(left.join(' '))).split(' ').where((w) => w.isNotEmpty).toList();
  }
  late final bool fresh, subtitled, dubbed;
  late final TitleKind? kind;
  Genre? genre;
  late final List<String> words;

  bool get filters => fresh || subtitled || dubbed || kind != null || genre != null;
  bool get isEmpty => words.isEmpty && !filters;

  /// [key] is the title's name in its loose spelling. With [forgiving], small typing mistakes still match.
  bool matches(Title t, String categoryName, {String? key, bool forgiving = false}) {
    if (kind != null && t.kind != kind) return false;
    final about = '${t.genre} $categoryName';
    if (genre != null && !genre!.matches(about)) return false;
    final language = '${t.rawName} $categoryName';
    if (subtitled && !language.contains('مترجم')) return false;
    if (dubbed && !language.contains('مدبلج')) return false;
    final name = key ?? loose(t.key);
    if (!forgiving) return words.every(name.contains);
    final parts = name.split(RegExp('[ /]'));
    return words.isNotEmpty &&
        words.every((w) => w.length < 4 ? parts.contains(w) : parts.any((p) => nearly(w, p, w.length < 7 ? 1 : 2)));
  }
}
