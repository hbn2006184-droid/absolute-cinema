import 'dart:math';
import 'dart:typed_data';

/// The sound of a film as a row of short codes, one for every 16 ms. Two copies of a film give nearly the same codes,
/// whatever their loudness, format or quality. The sound itself can't be made again from them.
class Soundprint {
  const Soundprint(this.codes, this.weights);

  /// 32 yes-or-no answers about how the tones moved since the moment before.
  final Uint32List codes;

  /// 0 where it is too quiet to say anything.
  final Uint8List weights;
  static const rate = 8000, hop = 128, _window = 2048, _bands = 33;
  static const step = hop / rate;
  double get seconds => codes.length * step;

  Soundprint part(double from, double to) {
    final a = (from / step).round().clamp(0, codes.length), b = (to / step).round().clamp(a, codes.length);
    return Soundprint(Uint32List.sublistView(codes, a, b), Uint8List.sublistView(weights, a, b));
  }

  /// Four bytes for each code, then one for each weight.
  Uint8List pack() {
    final all = ByteData(codes.length * 5);
    for (var i = 0; i < codes.length; i++) {
      all.setUint32(i * 4, codes[i], Endian.little);
      all.setUint8(codes.length * 4 + i, weights[i]);
    }
    return all.buffer.asUint8List();
  }

  static Soundprint unpack(Uint8List bytes) {
    final n = bytes.length ~/ 5, view = ByteData.sublistView(bytes);
    return Soundprint(
        Uint32List.fromList([for (var i = 0; i < n; i++) view.getUint32(i * 4, Endian.little)]), Uint8List.sublistView(bytes, n * 4, n * 5));
  }

  /// From one channel of 16-bit sound at [rate]. [tempo] and [pitch] say how much faster and higher this copy runs than
  /// the one it will be compared with, so its codes come out as if it did not.
  static Soundprint of(Int16List sound, {double tempo = 1, double pitch = 1}) {
    final hopHere = hop / tempo;
    final count = max(0, ((sound.length - _window) / hopHere).floor());
    final codes = Uint32List(count), weights = Uint8List(count);
    final edges = [
      for (var b = 0; b <= _bands; b++) (300 * pow(2800 / 300, b / _bands) * pitch * _window / rate).toDouble(),
    ];
    final hann = Float64List.fromList([for (var i = 0; i < _window; i++) .5 - .5 * cos(2 * pi * i / _window)]);
    final fft = _Fft(_window);
    var before = Float64List(_bands), now = Float64List(_bands);
    final re = Float64List(_window), im = Float64List(_window);
    for (var n = 0; n < count; n++) {
      final at = (n * hopHere).round();
      var loud = 0.0;
      for (var i = 0; i < _window; i++) {
        final v = sound[at + i].toDouble();
        loud += v * v;
        re[i] = v * hann[i];
        im[i] = 0;
      }
      fft.run(re, im);
      for (var b = 0; b < _bands; b++) {
        var sum = 1e-9;
        for (var k = edges[b].floor(); k < max(edges[b + 1].floor(), edges[b].floor() + 1); k++) {
          sum += re[k] * re[k] + im[k] * im[k];
        }
        now[b] = log(sum);
      }
      var code = 0;
      for (var b = 0; b < 32; b++) {
        if ((now[b] - now[b + 1]) - (before[b] - before[b + 1]) > 0) code |= 1 << b;
      }
      codes[n] = code;
      weights[n] = n > 0 && loud / _window > 16 ? 1 : 0;
      final t = before;
      before = now;
      now = t;
    }
    return Soundprint(codes, weights);
  }
}

/// Where a short piece lies in a longer one.
class SoundMatch {
  const SoundMatch(this.at, this.wrong, this.next);

  /// Seconds from the start of the long piece to the start of the short one.
  final double at;

  /// The share of answers that differ: near 0 for the same sound, near .5 for sounds that have nothing to do with each other.
  final double wrong;

  /// The same for the best place elsewhere. A place that is no better than another is only a guess.
  final double next;
  bool get sure => wrong < .40 && next - wrong > .05;
}

/// Lays [piece] on every place of [whole], also over its edges, as long as [least] seconds of both can be compared.
SoundMatch? findSound(Soundprint piece, Soundprint whole, {double least = 8}) {
  final n = piece.codes.length, m = whole.codes.length, need = (least / Soundprint.step).round();
  if (n < need || m < need) return null;
  final from = need - n, to = m - need;
  final score = Float64List(to - from + 1);
  for (var lag = from; lag <= to; lag++) {
    var bits = 0, of = 0;
    for (var i = max(0, -lag), end = min(n, m - lag); i < end; i++) {
      if (piece.weights[i] == 0 || whole.weights[i + lag] == 0) continue;
      bits += countOnes(piece.codes[i] ^ whole.codes[i + lag]);
      of++;
    }
    score[lag - from] = of < need ? 1 : bits / (of * 32);
  }
  var best = 0;
  for (var i = 1; i < score.length; i++) {
    if (score[i] < score[best]) best = i;
  }
  if (score[best] == 1) return null;
  final apart = (.5 / Soundprint.step).round();
  var next = .5;
  for (var i = 0; i < score.length; i++) {
    if ((i - best).abs() > apart && score[i] < next) next = score[i];
  }
  // Between two steps, where the curve through the best three has its lowest point.
  var fine = 0.0;
  if (best > 0 && best < score.length - 1 && score[best - 1] < 1 && score[best + 1] < 1) {
    final a = score[best - 1], b = score[best], c = score[best + 1], d = a - 2 * b + c;
    if (d > 0) fine = (a - c) / (2 * d);
  }
  return SoundMatch((best + from + fine) * Soundprint.step, score[best], next);
}

/// How many of the 32 answers are "yes".
int countOnes(int v) {
  v -= (v >> 1) & 0x55555555;
  v = (v & 0x33333333) + ((v >> 2) & 0x33333333);
  v = (v + (v >> 4)) & 0x0f0f0f0f;
  return ((v * 0x01010101) & 0xffffffff) >> 24;
}

class _Fft {
  _Fft(this.n)
      : _cos = Float64List.fromList([for (var i = 0; i < n ~/ 2; i++) cos(2 * pi * i / n)]),
        _sin = Float64List.fromList([for (var i = 0; i < n ~/ 2; i++) -sin(2 * pi * i / n)]);
  final int n;
  final Float64List _cos, _sin;
  void run(Float64List re, Float64List im) {
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final t = re[i];
        re[i] = re[j];
        re[j] = t;
        final u = im[i];
        im[i] = im[j];
        im[j] = u;
      }
    }
    for (var size = 2; size <= n; size <<= 1) {
      final half = size >> 1, skip = n ~/ size;
      for (var i = 0; i < n; i += size) {
        for (var k = 0; k < half; k++) {
          final c = _cos[k * skip], s = _sin[k * skip], a = i + k, b = a + half;
          final x = re[b] * c - im[b] * s, y = re[b] * s + im[b] * c;
          re[b] = re[a] - x;
          im[b] = im[a] - y;
          re[a] += x;
          im[a] += y;
        }
      }
    }
  }
}
