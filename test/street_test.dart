import 'dart:math';
import 'dart:typed_data';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/state/arrivals.dart';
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

  // A guest's player over a source that takes [answer] seconds to begin and then brings [speed] seconds of film in one.
  for (final (name, answer, speed, back) in [('quick', .3, 8.0, 3.0), ('usual', 1.5, 3.0, 6.0), ('slow', 4.0, 1.6, 15.0)]) {
    test('a guest over a $name line stays beside the host, wherever he goes', () {
      final f = Follower();
      var ours = 1001.5, end = 1001.5, stall = answer, rate = 0.0, line = 0.0, far = 0, worst = 0.0;
      double? since = 0;
      for (var t = 0.0; t < 400; t += .5) {
        if (t == 20) line = -18; // the copies were lined up
        final target = 1000 + t + line + (t >= 100 ? 1500 : 0) - (t >= 200 ? 2000 : 0) + (t >= 300 ? 60 : 0);
        if (t == 20 || t == 100 || t == 200 || t == 300) since = t;
        if (stall > 0) {
          stall -= .5;
        } else if (end - ours < 120) {
          end += speed * .5;
        }
        if (end - ours < .6) continue;
        final s = f.next(ours: ours, target: target, playing: true, base: 1, now: t, ahead: end - ours);
        final off = (ours - target).abs();
        if (since != null && off < .6 && s.seek == null) {
          expect(t - since, lessThan(back), reason: 'moved at $since');
          since = null;
        }
        if (t % 100 > 60) worst = max(worst, off);
        rate = s.hold ? 0 : s.rate;
        if (s.seek != null) {
          final loaded = s.seek! < end && s.seek! > ours - 60;
          ours = s.seek!;
          if (!loaded) {
            end = ours;
            stall = answer;
            far++;
          }
        }
        ours += .5 * rate;
      }
      expect(since, isNull);
      expect(worst, lessThan(.12));
      // One request for each time the host went far; asking again and again is what makes a player hang.
      expect(far, lessThan(6));
    });
  }

  test('a guest whose film is still loading is left in peace', () {
    final f = Follower();
    expect(f.next(ours: 100, target: 100, playing: true, base: 1, now: 0, ahead: 20).seek, isNull);
    final first = f.next(ours: 100.5, target: 3000, playing: true, base: 1, now: .5, ahead: 20);
    expect((first.far, first.seek! > 3000), (true, true));
    for (var t = 1.0; t < 14; t += .5) {
      final s = f.next(ours: first.seek!, target: 3000 + t - .5, playing: true, base: 1, now: t);
      expect(s.seek, isNull, reason: 'at $t');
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

  test('who comes in is told rarely, and who leaves never', () async {
    final said = <String>[];
    final door = Arrivals(said.add, gather: const Duration(milliseconds: 60), rest: const Duration(milliseconds: 400));
    addTearDown(door.close);
    Viewer v(String id, {bool ready = true}) => Viewer(id: id, name: id, avatar: 'fox', ready: ready);
    Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
    door
      ..start([v('old')])
      ..now([v('old'), v('a', ready: false)]);
    await wait(100);
    expect(said, isEmpty);
    door
      ..now([v('old'), v('a')])
      ..now([v('old'), v('a'), v('b')]);
    await wait(120);
    expect(said, ['a وb دخلوا']);
    // A weak line: out and in again.
    door
      ..now([v('old'), v('b')])
      ..now([v('old'), v('b'), v('a')]);
    await wait(100);
    door.now([v('b')]);
    await wait(500);
    expect(said, hasLength(1));
    // More than one in the quiet time after a line share the next.
    door.now([v('b'), v('c'), v('d'), v('e')]);
    await wait(120);
    expect(said.last, 'c وd وواحد ثاني دخلوا');
    door.now([v('b'), v('c'), v('d'), v('e'), v('f')]);
    await wait(120);
    expect(said, hasLength(2));
    await wait(400);
    expect(said.last, 'f دخل');
  });
}
