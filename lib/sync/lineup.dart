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
  const Step({this.seek, required this.rate});

  /// Where to jump to, in this copy's seconds.
  final double? seek;
  final double rate;
}

/// Keeps a guest beside the host: small distances are made up by running a little faster or slower, large ones by a jump.
class Follower {
  bool _closing = false, _stood = false, _landing = false;
  double _jumpedAt = -100, _late = .25;

  /// [ours] is where the player stands, [target] where it should, both in this copy's seconds, at the clock [now].
  Step next({required double ours, required double target, required bool playing, required double base, required double now}) {
    final off = ours - target;
    // What a jump costs is learned from where the last one landed, unless the host has moved meanwhile.
    if (_landing && playing) {
      _landing = false;
      if (off.abs() < 5) _late = (_late - off * .8).clamp(0, 4);
    }
    if (!playing) {
      _stood = true;
      return Step(seek: off.abs() > .25 && now - _jumpedAt > 1.5 ? _jump(target, now) : null, rate: base);
    }
    // Started again: what the news took on its way is made up at once, from what is loaded already.
    if (_stood) {
      _stood = false;
      if (off < -.35 && off > -4) return Step(seek: _jump(target + .15 * base, now), rate: base);
    }
    if (off.abs() > 2) {
      // A jump makes a slow line load again, so a film that is behind first gets time to run. One that is ahead has it loaded.
      if (now - _jumpedAt < (off < 0 && off > -15 ? 8 : 2)) return Step(rate: base * (off < 0 ? 1.08 : .92));
      _landing = true;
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
