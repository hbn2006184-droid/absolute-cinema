import 'dart:math';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import 'hear.dart';

/// A friend who isn't there, for trying the street alone. He shows a film from the viewer's own library,
/// stops it and moves it now and then, and walks in when the viewer plays one. Nothing of him reaches the server.
class Pretend {
  Pretend._(this._item, this._about, this._print, this._start, this._pos) : _at = ServerClock.here();
  static const id = 'pretend';
  static const viewer = Viewer(id: id, name: 'سالم', avatar: 'lion');

  /// Where his film is when he opens, past the makers' names. Tests have shorter films.
  static double begin = 600;

  final String _item, _print;
  final ShowAbout _about;
  final double _start;
  double _pos, _at;
  bool _playing = true;

  /// Which of his habits he has gone through, and when the guest sat down.
  int _did = 0;
  double? _sat;

  /// Opens his cinema. Null when no film of the library could be heard.
  static Future<Pretend?> open(AppState app) async {
    final client = app.client;
    if (client == null) return null;
    final seen = [for (final p in app.progress) if (p.kind == TitleKind.movie) app.byKey(p.titleKey)].nonNulls;
    final all = [...seen, ...app.movies.top.take(40), ...app.movies.titles.take(40)];
    // One with several copies tries the most: he plays another than the viewer will get.
    final many = all.where((t) => app.versions(t).length > 1).toList()..shuffle();
    final tries = [...many.take(2), ...(all.toList()..shuffle()).take(3)];
    for (final t in tries) {
      final mine = app.bestVersion(t);
      final his = app.versions(t).where((v) => v.id != mine.id).firstOrNull ?? mine;
      final from = begin;
      final h = await hear(client.movieUrl(his), from, 60, limit: const Duration(seconds: 20));
      if (h == null || h.seconds < begin * 2.5) continue;
      return Pretend._('pretend/${t.key}', ShowAbout(kind: TitleKind.movie, key: t.key, name: t.name, year: t.year, tmdbId: t.tmdbId, seconds: h.seconds),
          await printText(h.sound), from, from + 20);
    }
    return null;
  }

  double get _now => _playing ? _pos + ServerClock.here() - _at : _pos;
  void _set({double? to, bool? playing}) {
    _pos = to ?? _now;
    _at = ServerClock.here();
    _playing = playing ?? _playing;
  }

  Show _show(double ahead) {
    // He starts over long before the film ends.
    if (_now > _about.seconds * .92) _set(to: _start + 20);
    return Show(item: _item, about: _about, pos: _pos, at: _at + ahead, playing: _playing);
  }

  Neighbour neighbour(double ahead) =>
      Neighbour(id: id, name: viewer.name, avatar: viewer.avatar, show: _show(ahead));

  /// What the server would answer a guest of his.
  Map<String, dynamic> sit(Viewer guest, double ahead, {required bool ready, required bool wants}) {
    final now = ServerClock.here();
    if (!ready) {
      _sat = null;
      _did = 0;
    } else {
      final since = now - (_sat ??= now);
      if (_did == 0 && since > 40) {
        _did = 1;
        _set(playing: false);
      } else if (_did == 1 && since > 50) {
        _did = 2;
        _set(playing: true);
      } else if (_did == 2 && since > 80) {
        _did = 3;
        _set(to: min(_now + 300, _about.seconds * .8));
      }
    }
    final s = _show(ahead);
    return {
      'show': {'item': s.item, 'about': s.about.toJson(), 'pos': s.pos, 'at': s.at, 'playing': s.playing},
      'seats': [
        {'id': guest.id, 'name': guest.name, 'avatar': guest.avatar, 'ready': ready},
      ],
      if (wants) 'print': {'start': _start, 'codes': _print},
    };
  }

  // As a guest

  String? _in;
  double _knocked = 0;
  bool _heard = false;
  void heard() => _heard = true;

  /// Adds him to what the server says to a host: he knocks after a while, sits down once he has heard the film, and leaves later.
  Map<String, dynamic> join(String item, Map<String, dynamic> said) {
    final now = ServerClock.here();
    if (_in != item) {
      _in = item;
      _knocked = now + 20;
      _heard = false;
    }
    final since = now - _knocked;
    final here = since > 0 && since < 90;
    return {
      ...said,
      'alone': false,
      'ask': said['ask'] == true || (here && !_heard),
      'seats': [
        ...said['seats'] as List? ?? const [],
        if (here) {'id': id, 'name': viewer.name, 'avatar': viewer.avatar, 'ready': _heard},
      ],
    };
  }
}
