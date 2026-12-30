import '../core/discord.dart';
import '../data/models.dart';
import 'app_state.dart';
import 'prefs.dart';

/// Tells Discord the name of what plays, and nothing of where it comes from.
class Presence {
  Presence(this.app, {Discord? discord}) : _discord = discord ?? Discord();
  final AppState app;
  final Discord _discord;
  Object? _what;
  int _start = 0;

  static final _private = RegExp(r'\+\s?18|18\s?\+|xxx|adult|للكبار', caseSensitive: false);
  static final _tmdb = RegExp(r'^https://image\.tmdb\.org/t/p/[^/]+(/[^/?]+)$');

  /// Called again and again while a film plays; only a change is passed on. [poster] may be any picture: one of the source's is left out.
  void watching(Title t, {Episode? episode, required double pos, required double seconds, double speed = 1, String poster = ''}) {
    if (!app.prefs.on(Flag.discord) || app.prefs.on(Flag.pauseHistory) || seconds <= 0 || _private.hasMatch('${app.about(t)} ${t.rawName}')) return stop();
    final now = DateTime.now().millisecondsSinceEpoch, start = (now - pos * 1000 / speed).round();
    final path = _tmdb.firstMatch(poster)?[1] ?? _tmdb.firstMatch(t.poster)?[1];
    final what = (t.key, episode?.season, episode?.number, path, speed, seconds.round());
    // Time that runs as it should needs no word.
    if (what == _what && (start - _start).abs() < 3000) return;
    _what = what;
    _start = start;
    final state = episode != null && episode.number > 0 ? 'الموسم ${episode.season}، الحلقة ${episode.number}' : t.year == null ? null : '${t.year}';
    _discord.show({
      'type': 3,
      'details': _fits(t.name),
      if (state != null) 'state': _fits(state),
      'timestamps': {'start': start, 'end': start + (seconds * 1000 / speed).round()},
      if (path != null) 'assets': {'large_image': 'https://image.tmdb.org/t/p/w500$path', 'large_text': _fits(t.name)},
      'instance': false,
    });
  }

  void stop() {
    if (_what == null) return;
    _what = null;
    _discord.show(null);
  }

  /// Discord takes between 2 and 128 letters.
  static String _fits(String s) => s.length < 2 ? '$s\u2060\u2060' : s.length > 128 ? '${s.substring(0, 127)}…' : s;
}
