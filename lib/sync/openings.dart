import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import '../data/store.dart';
import 'hear.dart';
import 'intro.dart';
import 'soundprint.dart';

/// Listens to the first minutes of an episode, from what the player has loaded anyway, and finds the opening it shares
/// with episodes watched before. The first episode of a season only teaches it.
class OpeningWatch {
  OpeningWatch(this.store, this.key, this.season, this.episode, this.hear);
  final Store store;
  final String key;
  final int season, episode;

  /// The sound between two moments, or null when it is not there.
  final Future<(double, Heard)?> Function(double from, double to) hear;

  /// Openings come early; later on, alike sounds mean nothing.
  static const reach = 600;

  /// Ends a little before the sound does, so that nothing of the story is lost.
  static const _early = 1.0;

  (Duration, Duration)? found;
  final _sound = Int16List(reach * Soundprint.rate);
  double _end = 0, _heard = 0;
  bool _busy = false, over = false;
  int _misses = 0;

  /// Called again and again while the episode plays. [since] is where its loaded part begins and [end] where it ends.
  Future<bool> look(double since, double end) async {
    if (_busy || over || found != null) return false;
    final from = max(since, _end - .5), to = min(end, reach.toDouble());
    // Little by little costs more than it brings, but the last part is worth it.
    if (from >= reach - 15 || to - from < (to >= reach - 1 ? 12 : 25)) return false;
    _busy = true;
    try {
      final stop = min(to, from + 150);
      final got = await hear(from, stop);
      if (over) return false;
      if (got == null) {
        // A file that can't be heard is left in peace.
        if (++_misses > 4) over = true;
        return false;
      }
      final at = (got.$1 * Soundprint.rate).round(), s = got.$2.sound;
      for (var i = max(0, -at); i < s.length && at + i < _sound.length; i++) {
        _sound[at + i] = s[i];
      }
      _heard += s.length / Soundprint.rate;
      _end = max(stop, 0);
      final until = min(_sound.length, at + s.length);
      final before = store.openings(key, season, episode);
      final hint = Int16List.sublistView(_sound, 0, until);
      final (print, hit, own) = await Isolate.run(() => _compare(hint, before));
      if (over) return false;
      if (_heard > 60) store.keepOpening(key, season, episode, print);
      if (own != null) store.keepOpening(key, season, 0, own);
      if (hit == null) return false;
      found = (_time(hit.$1), _time(hit.$2 - _early));
      // Nothing more to learn: the season's own opening is known.
      over = true;
      return true;
    } catch (_) {
      over = true;
      return false;
    } finally {
      _busy = false;
    }
  }

  static Duration _time(double s) => Duration(milliseconds: (s * 1000).round());

  /// [before] holds the season's own opening under 0, once it is known, and the last episodes under their numbers.
  static (Uint8List, (double, double)?, Uint8List?) _compare(Int16List sound, Map<int, Uint8List> before) {
    final here = Soundprint.of(sound), print = here.pack();
    Shared? best;
    Uint8List? own;
    if (before[0] case final known?) {
      final s = sharedSound(here, Soundprint.unpack(known));
      if (s != null && !s.open) best = s;
    }
    if (best == null) {
      final others = [for (final e in before.entries) if (e.key != 0) sharedSound(here, Soundprint.unpack(e.value))];
      final fits = others.nonNulls.where((s) => !s.open).toList();
      // A short piece could be any music used twice, so two episodes have to have it.
      final sure = fits.where((s) => s.seconds >= 24 || fits.where((o) => (o.from - s.from).abs() < 3 && (o.to - s.to).abs() < 3).length > 1);
      for (final s in sure) {
        if (best == null || s.seconds > best.seconds) best = s;
      }
      if (best != null) own = here.part(best.from, best.to).pack();
    }
    // The window looks a little ahead: its middle is where the sound really is.
    const middle = .128;
    return (print, best == null ? null : (best.from + middle, best.to + middle), own);
  }
}
