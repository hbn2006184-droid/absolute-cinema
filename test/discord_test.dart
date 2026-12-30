import 'dart:convert';
import 'dart:typed_data';

import 'package:absolute_cinema/core/discord.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/prefs.dart';
import 'package:absolute_cinema/state/presence.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Discord that answers the greeting, in two pieces as a pipe may.
class _Line implements Line {
  final got = <(int, Map<String, dynamic>)>[];
  final _out = <Uint8List>[];
  bool alive = true, closed = false;
  @override
  bool write(Uint8List b) {
    if (!alive) return false;
    final h = ByteData.sublistView(b);
    expect(h.getUint32(4, Endian.little), b.length - 8);
    got.add((h.getUint32(0, Endian.little), jsonDecode(utf8.decode(b.sublist(8))) as Map<String, dynamic>));
    if (got.length == 1) {
      final r = Discord.frame(1, {'evt': 'READY'});
      _out.addAll([r.sublist(0, 5), r.sublist(5)]);
    }
    return true;
  }

  @override
  Uint8List? read() => !alive ? null : _out.isEmpty ? Uint8List(0) : _out.removeAt(0);
  @override
  void close() => closed = true;
}

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const film = Title(kind: TitleKind.movie, id: '1', key: 'movie/x/2020', name: 'فلم', rawName: 'SECRET| فلم', year: 2020, poster: 'http://source.invalid/user/pass/1.jpg');

  (AppState, Presence, List<_Line>) ready() {
    final lines = <_Line>[], s = AppState(Store.memory());
    final d = Discord(dial: () => (lines..add(_Line())).last, pause: const Duration(milliseconds: 100), again: const Duration(milliseconds: 300));
    addTearDown(d.dispose);
    return (s, Presence(s, discord: d), lines);
  }

  Map<String, dynamic>? last(_Line l) => (l.got.last.$2['args'] as Map)['activity'] as Map<String, dynamic>?;

  test('shows the film, nothing of the source, and goes away', () async {
    final (_, p, lines) = ready();
    p.watching(film, pos: 60, seconds: 6000);
    await _wait(1200);
    final l = lines.single;
    expect(l.got.first.$1, 0);
    expect(l.got.first.$2, {'v': 1, 'client_id': Discord.appId});
    expect(l.got, hasLength(2));
    final a = last(l)!;
    expect((a['type'], a['details'], a['state']), (3, 'فلم', '2020'));
    final t = a['timestamps'] as Map;
    expect((t['end'] as int) - (t['start'] as int), 6000000);
    expect(jsonEncode(l.got.last.$2), allOf(isNot(contains('source.invalid')), isNot(contains('SECRET')), isNot(contains('assets'))));
    // The same film a moment later is no news.
    p.watching(film, pos: 61.2, seconds: 6000);
    await _wait(500);
    expect(l.got, hasLength(2));
    // A jump is.
    p.watching(film, pos: 900, seconds: 6000, poster: 'https://image.tmdb.org/t/p/w342/a.jpg');
    await _wait(600);
    expect((last(l)!['assets'] as Map)['large_image'], 'https://image.tmdb.org/t/p/w500/a.jpg');
    p.stop();
    await _wait(600);
    expect(last(l), isNull);
  });

  test('finds Discord again after it was closed', () async {
    final (_, p, lines) = ready();
    p.watching(film, pos: 60, seconds: 6000);
    await _wait(1000);
    lines.single.alive = false;
    await _wait(1800);
    expect(lines.first.closed, isTrue);
    expect(lines, hasLength(2));
    expect(last(lines.last)!['details'], 'فلم');
  });

  test('says nothing when it was turned off, or watching is private', () async {
    final (s, p, lines) = ready();
    s.prefs.set(Flag.discord, false);
    p.watching(film, pos: 60, seconds: 6000);
    s.prefs
      ..set(Flag.discord, true)
      ..set(Flag.pauseHistory, true);
    p.watching(film, pos: 60, seconds: 6000);
    await _wait(600);
    expect(lines, isEmpty);
  });
}
