import 'dart:math';
import 'dart:typed_data';

import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/sync/hear.dart';
import 'package:absolute_cinema/sync/openings.dart';
import 'package:absolute_cinema/sync/soundprint.dart';
import 'package:flutter_test/flutter_test.dart';

import 'street_test.dart' show tune;

const rate = Soundprint.rate;
Int16List join(List<Int16List> all) => Int16List.fromList([for (final x in all) ...x]);
Int16List half(Int16List s) => Int16List.fromList([for (final v in s) v ~/ 2]);

void main() {
  /// Plays an episode whose sound is loaded [step] seconds at a time. Gives what was found, and how much was loaded by then.
  Future<((Duration, Duration)?, double)> watch(Store store, int episode, Int16List sound, {double step = 40}) async {
    final long = sound.length / rate;
    final w = OpeningWatch(store, 'series/x', 1, episode, (from, to) async {
      final a = (from * rate).round(), b = min(sound.length, (to * rate).round());
      return b - a < 9 * rate ? null : (from, Heard(Int16List.sublistView(sound, a, b), long));
    });
    for (var end = step; end < long + step; end += step) {
      if (await w.look(0, min(end, long))) return (w.found, min(end, long));
    }
    return (null, long);
  }

  test('an opening is known from the second episode on, wherever it lies', () async {
    final store = Store.memory(), theme = tune(40, seed: 7);
    expect((await watch(store, 1, join([tune(30, seed: 1), theme, tune(60, seed: 2)]))).$1, isNull);
    final (second, at) = await watch(store, 2, join([tune(55, seed: 3), half(theme), tune(60, seed: 4)]));
    expect(second!.$1.inMilliseconds / 1000, closeTo(55, .6));
    // Never past its end, and hardly before it.
    expect(second.$2.inMilliseconds / 1000, inInclusiveRange(93, 95));
    expect(at, greaterThan(95), reason: 'shown only once its end was heard');
    // The third needs only the opening itself, and one that begins at once is found as well.
    final (third, _) = await watch(store, 3, join([half(theme), tune(70, seed: 5)]));
    expect(third!.$2.inMilliseconds / 1000, inInclusiveRange(38, 40));
    // Another season may have another one.
    expect(store.openings('series/x', 2, 1), isEmpty);
  });

  test('no button without an opening', () async {
    final store = Store.memory();
    await watch(store, 1, join([tune(60, seed: 11), tune(8, seed: 7), tune(60, seed: 12)]));
    expect((await watch(store, 2, join([tune(40, seed: 13), tune(8, seed: 7), tune(60, seed: 14)]))).$1, isNull, reason: 'eight seconds could be anything');
    // A cut opening ends where it was cut.
    await watch(store, 3, join([tune(30, seed: 15), tune(50, seed: 8), tune(40, seed: 16)]));
    final (cut, _) = await watch(store, 4, join([tune(30, seed: 17), Int16List.sublistView(tune(50, seed: 8), 0, 30 * rate), tune(60, seed: 18)]));
    expect(cut!.$2.inMilliseconds / 1000, inInclusiveRange(58, 60));
  });
}
