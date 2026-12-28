import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'hear.dart';
import 'soundprint.dart';

/// How a friend's copy of a film lies against this device's own: his seconds = [tempo] × ours + [shift].
class Lineup {
  const Lineup({this.tempo = 1, this.shift = 0, this.sure = false});
  final double tempo, shift;

  /// Whether the sound itself said so.
  final bool sure;
  double his(double ours) => ours * tempo + shift;
  double ours(double his) => (his - shift) / tempo;
}

/// Speeds copies of one film are known to run at against each other.
const knownTempos = [1.0, 25 / 24, 25 / 23.976, 24 / 23.976, 24 / 25, 23.976 / 25, 23.976 / 24];

/// The speed two lengths point to, or null when they fit none of the known ones.
double? tempoOf(double his, double ours) {
  if (his <= 0 || ours <= 0) return null;
  final r = his / ours;
  // A maker's opening of some seconds changes the length a little too, so a film of the same speed comes first.
  double? best;
  for (final t in knownTempos) {
    if ((r / t - 1).abs() < (t == 1 ? .012 : .004) && (best == null || (r / t - 1).abs() + .004 < (r / best - 1).abs())) best = t;
  }
  return best;
}

/// How much the second half of a piece slips against the first: nothing when the speed is right.
double? _slip(Soundprint piece, Soundprint whole) {
  final n = piece.codes.length ~/ 2;
  SoundMatch? at(int from) => findSound(
      Soundprint(Uint32List.sublistView(piece.codes, from, from + n), Uint8List.sublistView(piece.weights, from, from + n)), whole);
  final a = at(0), b = at(n);
  if (a == null || b == null || !a.sure || !b.sure) return null;
  final apart = n * Soundprint.step, s = (b.at - a.at - apart) / apart;
  return s.abs() > .01 ? null : s;
}

/// Finds a piece of this device's copy, heard from [from], in his print that begins at his [start].
Future<Lineup?> lineUp(Int16List sound, double from, String print, double start, {double? hint}) => Isolate.run(() {
      final his = readPrint(print);
      final speeds = [
        // Higher as well as faster, then faster with its tone put right.
        for (final t in {if (hint != null) hint, ...knownTempos}) ...[(t, t), if (t != 1) (t, 1.0)],
      ];
      final fits = <(double, SoundMatch, double?)>[];
      for (final (t, pitch) in speeds) {
        final piece = Soundprint.of(sound, tempo: t, pitch: pitch);
        final m = findSound(piece, his);
        if (m != null && m.sure) fits.add((t, m, _slip(piece, his)));
      }
      if (fits.isEmpty) return null;
      fits.sort((a, b) => a.$2.wrong.compareTo(b.$2.wrong));
      var best = fits.first;
      // Some of the speeds are only a thousandth apart. Both ends of the piece must then agree on the place;
      // where they can't tell, the plainer speed is the likelier.
      for (final f in fits.skip(1)) {
        if ((f.$1 / best.$1 - 1).abs() > .002 || f.$1 == best.$1) continue;
        final a = best.$3, b = f.$3;
        final better = a != null && b != null && (a.abs() - b.abs()).abs() > .0002
            ? b.abs() < a.abs()
            : knownTempos.indexOf(f.$1) < knownTempos.indexOf(best.$1);
        if (better) best = f;
      }
      return Lineup(tempo: best.$1, shift: start + best.$2.at - from * best.$1, sure: true);
    });

/// What a guest's player should do now to stand where the host stands.
class Step {
  const Step({this.seek, required this.rate, this.hold = false, this.far = false});

  /// Where to jump to, in this copy's seconds.
  final double? seek;
  final double rate;

  /// Stand still for a moment, until the host has caught up.
  final bool hold;

  /// A jump to a part that has yet to be loaded.
  final bool far;
}

/// Keeps a guest beside the host. Small distances are made up by running a little faster or slower, and by jumps inside what is
/// loaded already. A part that has yet to load is asked for once, and then left in peace until it is there.
class Follower {
  bool _closing = false, _landing = false;
  double _jumpedAt = -100, _farAt = -100, _late = 2;
  double? _saw, _sawAt;

  /// [ours] is where the player stands, [target] where it should, both in this copy's seconds, at the clock [now].
  /// [ahead] is how much is loaded past [ours].
  Step next({required double ours, required double target, required bool playing, required double base, required double now, double ahead = 0}) {
    final off = ours - target;
    // The host went somewhere else, or the copies were lined up anew.
    final went = _saw != null && (target - _saw! - (playing ? (now - _sawAt!) * base : 0)).abs() > 2.5;
    _saw = target;
    _sawAt = now;
    if (went) _landing = false;
    if (!playing) {
      final near = off.abs() < 3 || (off < 0 && ahead > -off);
      return Step(seek: off.abs() > .25 && (went || now - _jumpedAt > (near ? 1.5 : 15)) ? _jump(target, now) : null, rate: base, far: !near);
    }
    if (_landing) {
      // What a far jump costs is learned from where it landed.
      _landing = false;
      if (off.abs() < 30) _late = (_late - off * .8).clamp(0, 20);
    }
    if (off.abs() < .6) {
      if (off.abs() <= (_closing ? .025 : .08)) {
        _closing = false;
        return Step(rate: base);
      }
      _closing = true;
      return Step(rate: base * (1 - (off * .3).clamp(-.08, .08)));
    }
    // Behind, with the place loaded already: that costs nothing.
    if (off < 0 && ahead > -off + 1) return Step(seek: _jump(target + .15 * base, now), rate: base);
    // Ahead: a short wait is quieter than going back. What has just been shown is still here, so further than that costs little too.
    if (off > 0 && off < 3) return Step(rate: base, hold: true);
    if (off > 0 && now - _farAt > off * 1.2 + 2 && off < 40) return Step(seek: _jump(target + .15 * base, now), rate: base);
    // Behind, and the rest is still coming: run a little faster and give it time.
    if (off < 0 && off > -30 && !went && now - _farAt < 45) return Step(rate: base * 1.08);
    if (!went && now - _farAt < 15) return Step(rate: base * (off < 0 ? 1.08 : .92));
    _landing = true;
    _farAt = now;
    return Step(seek: _jump(target + _late * base, now), rate: base, far: true);
  }

  double _jump(double to, double now) {
    _jumpedAt = now;
    _closing = false;
    return max(0, to);
  }
}
