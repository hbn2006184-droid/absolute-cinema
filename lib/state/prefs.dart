import '../data/store.dart';

/// Switches in the settings, with what each starts as.
enum Flag {
  intro(true), hero(true), ranks(true), onlyMine(true), liveRecents(true), liveAll(true),
  autoNext(true), skipButton(true), autoSkip(false), oneTap(true), sharePlace(true), autoVersion(true),
  failover(true), subBold(false), keepDelay(true), cleanNames(true), mergeChannels(true), showDead(false),
  pauseHistory(false), newEpisodes(true), discord(true), arrivals(true);

  const Flag(this.start);
  final bool start;
}

/// Choices in the settings. The first is what each starts as.
enum Pick {
  startPage({'home': 'الرئيسية', 'movies': 'أفلام', 'series': 'مسلسلات', 'live': 'مباشر', 'matches': 'المباريات', 'street': 'الشارع'}),
  posterSize({'m': 'وسط', 's': 'صغير', 'l': 'كبير'}),
  liveStart({'last': 'آخر قسم', 'favorites': 'المفضلة', 'recents': 'شوهد مؤخراً', 'all': 'كل القنوات'}),
  audioLang({'': 'الأصلية', 'ar': 'العربية', 'en': 'الإنكليزية'}),
  fit({'contain': 'الأصلي', 'cover': 'يملي الشاشة', 'fill': 'ممدود', '16:9': '16:9', '4:3': '4:3', '21:9': '21:9'}),
  quality({'fhd': 'FHD', 'uhd': '4K', 'hd': 'HD'}),
  version({'sub': 'مترجم', 'dub': 'مدبلج'}),
  subLang({'ar': 'العربية', 'en': 'الإنكليزية', 'off': 'بدون'}),
  subSize({'m': 'وسط', 's': 'صغير', 'l': 'كبير', 'xl': 'كبير كلش'}),
  subColor({'white': 'أبيض', 'yellow': 'أصفر', 'green': 'أخضر', 'blue': 'أزرق'}),
  subBack({'none': 'بدون', 'half': 'نص شفافة', 'full': 'سوداء'}),
  subEdge({'outline': 'حافة', 'none': 'بدون', 'shadow': 'ظل'}),
  subPlace({'low': 'جوه', 'raised': 'أعلى شوية', 'top': 'فوق'}),
  infoLang({'ar': 'العربية', 'en': 'الإنكليزية'}),
  refreshEvery({'24': 'كل يوم', '6': 'كل 6 ساعات', '12': 'كل 12 ساعة', '72': 'كل 3 أيام'}),
  expiryWarn({'7': 'قبل 7 أيام', '14': 'قبل أسبوعين', '3': 'قبل 3 أيام', '0': 'بدون تنبيه'});

  const Pick(this.options);
  final Map<String, String> options;
}

/// Settings kept on this device. Reads come from memory, since pages ask on every draw.
class Prefs {
  Prefs(this._store, this._changed);
  final Store _store;
  final void Function() _changed;
  final _known = <String, String?>{};

  /// Reads everything again, after another device changed it.
  void reload() => _known.clear();

  String? _read(String k) => _known.putIfAbsent(k, () => _store.setting('pref:$k'));
  void _write(String k, String v) {
    _known[k] = v;
    _store.setSetting('pref:$k', v);
    _changed();
  }

  bool on(Flag f) => switch (_read(f.name)) { null => f.start, final v => v == '1' };
  void set(Flag f, bool v) => _write(f.name, v ? '1' : '0');
  String get(Pick p) {
    final v = _read(p.name);
    return v != null && p.options.containsKey(v) ? v : p.options.keys.first;
  }

  void choose(Pick p, String v) => _write(p.name, v);
}
