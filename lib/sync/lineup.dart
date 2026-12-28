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

/// Finds a piece of this device's copy, heard from [from], in his print that begins at his [start].
Future<Lineup?> lineUp(Int16List sound, double from, String print, double start, {double? hint}) => Isolate.run(() {
      final his = readPrint(print);
      final speeds = [
        // Higher as well as faster, then faster with its tone put right.
        for (final t in {if (hint != null) hint, ...knownTempos}) ...[(t, t), if (t != 1) (t, 1.0)],
      ];
      SoundMatch? best;
      var tempo = 1.0;
      for (final (t, pitch) in speeds) {
        final m = findSound(Soundprint.of(sound, tempo: t, pitch: pitch), his);
        if (m == null || !m.sure || (best != null && m.wrong >= best.wrong)) continue;
        best = m;
        // Two of the speeds are a thousandth apart, so all are tried and the best fit wins.
        tempo = t;
      }
      return best == null ? null : Lineup(tempo: tempo, shift: start + best.at - from * tempo, sure: true);
    });

/// What a guest's player should do now to stand where the host stands.
class Step {
  const Step({this.seek, required this.rate});

  /// Where to jump to, in this copy's seconds.
  final double? seek;
  final double rate;
}

/// Keeps a guest beside the host: small distances are made up by running a little faster or slower, large ones by a jump.
class Follower {
  bool _closing = false;
  double _jumpedAt = -100, _late = .25;

  /// [ours] is where the player stands, [target] where it should, both in this copy's seconds, at the clock [now].
  Step next({required double ours, required double target, required bool playing, required double base, required double now}) {
    final off = ours - target;
    if (!playing) return Step(seek: off.abs() > .25 && now - _jumpedAt > 1.5 ? _jump(target, now) : null, rate: base);
    if (off.abs() > 1.2) {
      if (now - _jumpedAt < 3) return Step(rate: base);
      // What a jump costs is learned from where the last one landed.
      if (now - _jumpedAt < 12) _late = (_late - off).clamp(0, 4);
      return Step(seek: _jump(target + _late * base, now), rate: base);
    }
    if (off.abs() > (_closing ? .025 : .08)) {
      _closing = true;
      return Step(rate: base * (1 - (off * .3).clamp(-.08, .08)));
    }
    _closing = false;
    return Step(rate: base);
  }

  double _jump(double to, double now) {
    _jumpedAt = now;
    _closing = false;
    return max(0, to);
  }
}
