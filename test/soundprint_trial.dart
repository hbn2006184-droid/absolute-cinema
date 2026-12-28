import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../lib/sync/soundprint.dart';

/// One side holds two minutes around the moment, the other listens to 20 seconds where it thinks that moment is.
void main(List<String> args) {
  final piece = double.parse(args.isEmpty ? '20' : args[0]);
  Int16List cut(String f, double from, double len) {
    final r = File(f).openSync();
    r.setPositionSync(max(0, (from * 8000).round()) * 2);
    final b = r.readSync((len * 8000).round() * 2);
    r.closeSync();
    return Int16List.sublistView(Uint8List.fromList(b.sublist(0, b.length & ~1)));
  }

  final out = <String, List<(bool, double, double, double)>>{};
  final w = Stopwatch()..start();
  var n = 0;
  for (final j in jsonDecode(File('/tmp/pc/jobs.json').readAsStringSync()) as List) {
    final t = j['t'] as double, tempo = (j['tempo'] as num).toDouble(), pitch = (j['pitch'] as num).toDouble();
    final whole = Soundprint.of(cut(j['a'] as String, t - 60, 120));
    // The other copy at the same clock, scaled by the known speed.
    final there = t / tempo;
    final p = Soundprint.of(cut(j['b'] as String, there, piece / tempo), tempo: tempo, pitch: pitch);
    final m = findSound(p, whole);
    // What the other copy shows at [there] is this moment of the film.
    var truth = (there - (j['off'] as num)) * tempo;
    if (j['kind'] == 'cut' && there >= 300) truth += 40;
    final got = m == null ? -99.0 : t - 60 + m.at;
    out.putIfAbsent('${j['kind']}', () => []).add((m?.sure ?? false, got - truth, m?.wrong ?? 1, m?.next ?? 1));
    n++;
  }
  stdout.writeln('${w.elapsedMilliseconds / n} ms each');
  out.forEach((k, l) {
    final sure = l.where((x) => x.$1).toList(), right = sure.where((x) => x.$2.abs() < .15).toList();
    final e = [for (final x in right) (x.$2 * 1000).abs()]..sort();
    final x = [for (final v in l) v.$3]..sort();
    stdout.writeln('${k.padRight(7)} of ${l.length}: sure ${sure.length}, right ${right.length}, worst error ${e.isEmpty ? '-' : e.last.toStringAsFixed(0)} ms, wrong bits median ${x[x.length ~/ 2].toStringAsFixed(3)}, false: ${[for (final v in sure) if (v.$2.abs() >= .15) '${v.$2.toStringAsFixed(1)}s ${v.$3.toStringAsFixed(2)}/${v.$4.toStringAsFixed(2)}'].take(5)}');
  });
}
