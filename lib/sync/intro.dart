import 'dart:math';
import 'dart:typed_data';

import 'soundprint.dart';

/// A stretch of sound two episodes share, in seconds: where it lies in each.
class Shared {
  const Shared(this.from, this.to, this.other, {this.open = false});

  /// In the episode that plays, and where the same begins in the other one.
  final double from, to, other;

  /// It runs into the end of what was heard, so where it ends is not known yet.
  final bool open;
  double get seconds => to - from;
}

/// The opening of a series is the longest sound its episodes have in common near their beginning. Whatever is spoken over it,
/// or was cut otherwise, sounds different and is not part of it, so nothing of the story can lie inside.
Shared? sharedSound(Soundprint here, Soundprint other, {double least = 15, double most = 200}) {
  const skip = 4, block = 16; // One answer in four, sixteen of them for each second.
  final n = here.codes.length, m = other.codes.length, need = (least * .8 / Soundprint.step).round();
  var bestLag = 0, best = 0.0;
  for (var lag = need - n; lag <= m - need; lag++) {
    final start = max(0, -lag), end = min(n, m - lag);
    var bits = 0, of = 0, count = 0, run = 0.0, gap = 0, sum = 0.0;
    for (var i = start; i < end; i += skip) {
      if (here.weights[i] != 0 && other.weights[i + lag] != 0) {
        bits += countOnes(here.codes[i] ^ other.codes[i + lag]);
        of++;
      }
      if (++count < block) continue;
      final wrong = of < block ~/ 2 ? .5 : bits / (of * 32);
      bits = of = count = 0;
      if (wrong < .36) {
        run++;
        sum += .5 - wrong;
        gap = 0;
        if (run >= least * .6 && sum > best) {
          best = sum;
          bestLag = lag;
        }
      } else if (++gap > 1) {
        run = sum = 0;
        gap = 0;
      }
    }
  }
  if (best == 0) return null;
  return _edges(here, other, bestLag, least, most);
}

/// The exact ends of what fits at [lag]: the longest stretch without half a second that differs.
Shared? _edges(Soundprint a, Soundprint b, int lag, double least, double most) {
  const half = 20; // Frames to each side: .65 s together.
  final start = max(0, -lag), end = min(a.codes.length, b.codes.length - lag), n = end - start;
  if (n < half * 4) return null;
  final bits = Int32List(n + 1), of = Int32List(n + 1);
  for (var i = 0; i < n; i++) {
    final heard = a.weights[start + i] != 0 && b.weights[start + i + lag] != 0;
    bits[i + 1] = bits[i] + (heard ? countOnes(a.codes[start + i] ^ b.codes[start + i + lag]) : 0);
    of[i + 1] = of[i] + (heard ? 1 : 0);
  }
  double wrong(int from, int to) => of[to] == of[from] ? .5 : (bits[to] - bits[from]) / ((of[to] - of[from]) * 32);
  // Two copies of the same music differ by about as much all along. Where they suddenly differ more, someone speaks over it.
  final all = [for (var i = half; i <= n - half; i += half) wrong(i - half, i + half)].where((w) => w < .36).toList()..sort();
  if (all.isEmpty) return null;
  final limit = min(.38, all[all.length ~/ 3] + .09);
  var bestFrom = 0, bestTo = 0, from = -1, bad = 0;
  for (var i = half; i <= n - half; i++) {
    final w = wrong(i - half, i + half);
    if (w < limit) {
      if (from < 0) from = i;
      bad = 0;
      if (i - from > bestTo - bestFrom) {
        bestFrom = from;
        bestTo = i;
      }
    } else if (from >= 0 && ++bad > 24) {
      // A cough of a third of a second may pass; anything longer ends it.
      from = -1;
      bad = 0;
    }
  }
  final seconds = (bestTo - bestFrom) * Soundprint.step;
  if (seconds < least || seconds > most || wrong(bestFrom, bestTo) > .33) return null;
  // Mostly silence is no opening.
  if (of[bestTo] - of[bestFrom] < (bestTo - bestFrom) * .7) return null;
  return Shared((start + bestFrom) * Soundprint.step, (start + bestTo) * Soundprint.step, (start + bestFrom + lag) * Soundprint.step,
      open: start + bestTo > a.codes.length - half * 4);
}
