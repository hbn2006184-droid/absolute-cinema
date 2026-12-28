import 'dart:math';
import 'dart:typed_data';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/state/street.dart';
import 'package:absolute_cinema/sync/hear.dart';
import 'package:absolute_cinema/sync/lineup.dart';
import 'package:absolute_cinema/sync/soundprint.dart';
import 'package:flutter_test/flutter_test.dart';

/// Random notes over a little noise, different at every moment.
Int16List tune(double seconds, {int seed = 1}) {
  final r = Random(seed), out = Int16List((seconds * Soundprint.rate).round());
  for (var at = 0; at < out.length;) {
    final n = 700 + r.nextInt(3000), tones = [for (var i = 0; i < 3; i++) 250 + r.nextDouble() * 2800];
    for (var i = 0; i < n && at + i < out.length; i++) {
      var v = 0.0;
      for (final f in tones) {
        v += sin(2 * pi * f * i / Soundprint.rate) * 2400 * exp(-3 * i / n);
      }
      out[at + i] = (v + (r.nextDouble() - .5) * 500).round();
    }
    at += n;
  }
  return out;
}

/// The same sound played [by] times faster and higher.
Int16List faster(Int16List s, double by) => Int16List.fromList([
      for (var i = 0; i < s.length / by - 1; i++)
        () {
          final x = i * by, k = x.floor();
          return (s[k] * (1 - x + k) + s[min(k + 1, s.length - 1)] * (x - k)).round();
        }(),
    ]);

void main() {
  test('two copies of a film are lined up by their sound', () async {
    final film = tune(150);
    final print = await printText(Int16List.sublistView(film, 40 * Soundprint.rate, 100 * Soundprint.rate));
    expect(print.length, lessThan(60000));

    // A copy with ten seconds of something else before it, quieter.
    final late = Int16List.fromList([...tune(10, seed: 9), for (final v in film) v ~/ 4]);
    final a = (await lineUp(Int16List.sublistView(late, 65 * Soundprint.rate, 85 * Soundprint.rate), 65, print, 40))!;
    expect((a.tempo, a.sure), (1.0, true));
    expect(a.his(65), closeTo(55, .03));
    expect(a.ours(a.his(123)), closeTo(123, 1e-6));

    // A copy that runs a twenty-fourth faster.
    final quick = faster(film, 25 / 24);
    final b = (await lineUp(Int16List.sublistView(quick, 60 * Soundprint.rate, 80 * Soundprint.rate), 60, print, 40))!;
    expect(b.tempo, closeTo(25 / 24, 1e-9));
    expect(b.his(70), closeTo(70 * 25 / 24, .03));

    // Another film is never taken for it.
    expect(await lineUp(tune(20, seed: 5), 60, print, 40), isNull);
  });

  test('lengths tell the speed, and an opening of some seconds does not mislead', () {
    expect(tempoOf(7200, 7200), 1);
    expect(tempoOf(7200, 7212), 1);
    expect(tempoOf(7200, 7200 / (25 / 24)), closeTo(25 / 24, 1e-9));
    expect(tempoOf(7200, 6000), isNull);
    expect(tempoOf(0, 6000), isNull);
  });

  test('a guest reaches the host and stays beside him', () {
    for (final (start, cost) in [(-6.0, .6), (3.0, .1), (.5, .3), (-40.0, 1.6)]) {
      final f = Follower();
      var ours = 100 + start, rate = 1.0, jumps = 0, busy = 0.0, worst = 0.0;
      for (var t = 0.0; t < 60; t += .5) {
        final target = 100 + t;
        if (busy > 0) {
          busy -= .5;
          if (busy < 0) ours += -busy * rate;
        } else {
          ours += t == 0 ? 0 : .5 * rate;
          final s = f.next(ours: ours, target: target, playing: true, base: 1, now: t);
          rate = s.rate;
          if (s.seek != null) {
            ours = s.seek!;
            busy = cost;
            jumps++;
          }
        }
        if (t > 40) worst = max(worst, (ours - target).abs());
      }
      expect(worst, lessThan(.1), reason: 'from $start');
      expect(jumps, lessThan(5));
    }
  });

  test('when the host moves the film, a guest lands beside him', () {
    final f = Follower();
    var ours = 100.0, busy = 0.0, rate = 1.0, moved = 0.0, settled = -1.0;
    for (var t = 0.0; t < 90; t += .5) {
      if (t == 10) moved = -24; // the copies were lined up
      if (t == 40) moved += 125;
      if (t == 65) moved -= 60;
      final target = 100 + t + moved;
      if (busy > 0) {
        busy -= .5;
      } else {
        ours += .5 * rate;
        final s = f.next(ours: ours, target: target, playing: true, base: 1, now: t);
        rate = s.rate;
        if (s.seek != null) {
          ours = s.seek!;
          busy = .5;
        }
      }
      if (t == 40 || t == 65) settled = -1;
      if (settled < 0 && (ours - target).abs() < 1) settled = t;
      if (t == 60) expect(settled - 40, lessThan(3));
      if (t == 85) expect(settled - 65, lessThan(3));
      if (t == 60 || t == 85) expect((ours - target).abs(), lessThan(.15));
    }
  });

  test('a stopped film is put on the same picture, once', () {
    final f = Follower();
    expect(f.next(ours: 52, target: 50, playing: false, base: 1, now: 10).seek, 50);
    expect(f.next(ours: 51.9, target: 50, playing: false, base: 1, now: 10.5).seek, isNull);
    expect(f.next(ours: 50.1, target: 50, playing: false, base: 1, now: 13).seek, isNull);
  });

  test('what is said about a film holds no address, and comes back the same', () {
    const a = ShowAbout(kind: TitleKind.series, key: 'series/x/2020', name: 'س', season: 2, episode: 5, seconds: 2700, rate: 1.25);
    expect('${a.toJson()}', isNot(contains('http')));
    final b = ShowAbout.fromJson(a.toJson().cast());
    expect((b.kind, b.key, b.season, b.episode, b.rate, b.waits), (a.kind, a.key, 2, 5, 1.25, false));
    final s = Show(item: 'i', about: b, pos: 10, at: 100, playing: true);
    expect(s.placeAt(104), 15);
    expect(Show(item: 'i', about: b, pos: 10, at: 100, playing: false).placeAt(104), 10);
  });

  test('the quickest answer sets the clock', () {
    final c = ServerClock()
      ..learn(10, 12, 116)
      ..learn(20, 20.1, 125.05)
      ..learn(30, 31, 140);
    expect(c.ahead, closeTo(105, .001));
  });
}
