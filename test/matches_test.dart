import 'dart:convert';

import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/matches_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/matches.dart';
import 'package:absolute_cinema/ui/match_bits.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object?> _m(String id, String home, String away, String start, {String state = 'soon', List<String> on = const [], int? h, int? a, String? minute}) => {
      'id': id, 'sport': 'football', 'league': 's24', 'start': start, 'state': state, 'minute': minute, 'hs': h, 'as': a, 'channels': on,
      'home': {'id': 's$home', 'name': home, 'color': 'DB0007', 'logo': true}, 'away': {'id': 's$away', 'name': away, 'logo': false},
    };

void main() {
  final now = DateTime.utc(2026, 12, 30, 20, 3).toLocal();
  setUp(() {
    Matches.still = true;
    Matches.clock = () => now;
  });
  tearDown(() => Matches.clock = DateTime.now);

  Matches ready(List<Map<String, Object?>> list, {List<Channel> channels = const [], List<Category> cats = const []}) {
    final s = AppState(Store.memory())..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'));
    s.apply(groupChannels(channels, cats), const {}, const {});
    s.categories = cats;
    return Matches(s,
        client: MatchesClient(client: MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode({
              'ready': true, 'checked': null, 'leagues': {'s24': {'name': 'الدوري', 'order': 2, 'table': true}}, 'matches': list,
            })), 200))));
  }

  test('match times are told in twelve hours', () {
    String at(int h, int m) => clockOf(DateTime(2026, 12, 30, h, m));
    expect([at(0, 5), at(9, 0), at(12, 30), at(21, 0), at(23, 45)], ['12:05 ص', '9:00 ص', '12:30 م', '9:00 م', '11:45 م']);
  });

  test('reads a day', () async {
    final m = ready([_m('s1', 'A', 'B', '2026-12-30T19:30:00Z', state: 'live', h: 1, a: 2, minute: "33'", on: ['bein:1'])]);
    await m.load(now);
    final g = m.on(now)!.games.single;
    expect((g.hs, g.as, g.minute, g.isLive(now), standing(g, now)), (1, 2, '33', true, 'الدقيقة 33'));
    expect(g.home.picture, endsWith('?logo=sA'));
    expect(g.away.picture, isEmpty);
    expect(Team.fromJson(jsonDecode(jsonEncode(g.home.toJson())) as Map<String, dynamic>).color, g.home.color);
  });

  test('a match that should have begun counts as live though the scores are late', () async {
    final m = ready([_m('s1', 'A', 'B', '2026-12-30T20:00:00Z'), _m('s2', 'C', 'D', '2026-12-30T15:00:00Z'), _m('s3', 'E', 'F', '2026-12-30T20:15:00Z')]);
    await m.load(now);
    expect(m.on(now)!.games.map((g) => g.at(now)), [Stage.live, Stage.done, Stage.soon]);
    expect(standing(m.on(now)!.games.last, now), 'بعد 12 دقيقة');
  });

  test('the big ticket is for the viewer first', () async {
    final m = ready([
      _m('s1', 'A', 'B', '2026-12-30T19:30:00Z', state: 'live', on: ['bein:1']),
      _m('s2', 'C', 'D', '2026-12-30T19:30:00Z', state: 'live'),
      _m('s3', 'E', 'F', '2026-12-30T22:00:00Z', on: ['bein:2']),
    ]);
    await m.load(now);
    final games = m.on(now)!.games;
    expect(m.first(games)!.id, 's1');
    m.toggle(games[1].away);
    expect(m.first(games)!.id, 's2');
    expect(Matches(m.app).teams.single.id, 'sD', reason: 'kept on the device');
    expect(m.first([games[2]])!.id, 's3');
  });

  const cats = [Category('1', 'AR | BEIN SPORTS'), Category('2', 'AR | BEIN 4K'), Category('3', 'TR | SPOR')];
  const channels = [
    Channel(id: 'a', name: 'AR: beIN SPORTS 1 HD', categoryId: '1'), Channel(id: 'b', name: 'AR: beIN SPORTS 1 FHD', categoryId: '1'),
    Channel(id: 'c', name: 'BEIN SPORTS 1 4K', categoryId: '2'), Channel(id: 'd', name: 'TR: beIN SPORTS 1', categoryId: '3'),
    Channel(id: 'e', name: 'Thmanyah 1 HD', categoryId: '1'), Channel(id: 'f', name: 'Thmanyah 2 HD', categoryId: '1'),
    Channel(id: 'g', name: 'Some Other Channel', categoryId: '1'),
  ];

  test('one hall holds every quality of a channel, best first', () async {
    final m = ready([_m('s1', 'A', 'B', '2026-12-30T19:30:00Z', on: ['bein:1', 'bein:4']), _m('s2', 'C', 'D', '2026-12-30T19:30:00Z', on: ['thmanyah:any'])], channels: channels, cats: cats);
    await m.load(now);
    final [first, second] = m.on(now)!.games;
    final hall = m.hallsOf(first).single;
    expect((hall.label, hall.sure, hall.group.variants.map((v) => v.channel.id).join()), ('beIN 1', true, 'cba'));
    expect(m.hallsOf(second).map((h) => (h.id, h.sure)), [('thmanyah:1', false), ('thmanyah:2', false)]);
  });

  test('the viewer can say which channel it is', () async {
    final m = ready([_m('s1', 'A', 'B', '2026-12-30T19:30:00Z', on: ['bein:1'])], channels: channels, cats: cats);
    await m.load(now);
    final other = m.app.groups.firstWhere((g) => g.name.contains('Other'));
    m.pick('bein:1', other);
    expect(m.hallsOf(m.on(now)!.games.single).single.group.key, other.key);
    m.pick('bein:1', null);
    expect(m.hallsOf(m.on(now)!.games.single).single.group.variants.length, 3);
  });

  test('says so when the server does not answer, and keeps what it had', () async {
    final m = Matches(AppState(Store.memory()), client: MatchesClient(client: MockClient((_) async => http.Response('', 500))));
    m.pose(now, const GameDay());
    await m.load(now);
    expect((m.failed, m.on(now) != null), (true, true));
  });

  test('names of the halls', () {
    expect(['bein:1', 'bein:4k', 'bein:en2', 'bein:max1', 'thmanyah:any', 'thmanyah:3'].map(hallName), ['beIN 1', 'beIN 4K', 'beIN EN 2', 'beIN MAX 1', 'ثمانية', 'ثمانية 3']);
  });
}
