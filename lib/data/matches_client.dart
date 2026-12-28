import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'account_client.dart';

enum Sport {
  football('كرة القدم'), basketball('NBA'), tennis('التنس');

  const Sport(this.label);
  final String label;
}

enum Stage { soon, live, half, done, off }

class Team {
  const Team({required this.id, required this.name, this.en = '', this.color, this.crest = false, this.country});
  factory Team.fromJson(Map<String, dynamic> j) => Team(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      en: '${j['en'] ?? ''}',
      color: j['color'] is String ? int.tryParse('FF${j['color']}', radix: 16) : null,
      crest: j['logo'] == true,
      country: j['country'] as String?);
  final String id, name, en;
  final int? color;
  final bool crest;

  /// Three letters, for tennis players.
  final String? country;

  /// Kept by our own server, so nothing about the viewer reaches anyone else.
  String get picture => crest ? '${MatchesClient.address}?logo=$id' : '';
  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'en': en, 'logo': crest,
        if (color case final c?) 'color': (c & 0xFFFFFF).toRadixString(16).padLeft(6, '0'),
      };
  @override
  bool operator ==(Object other) => other is Team && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

class Game {
  const Game({
    required this.id, required this.sport, required this.league, required this.start, required this.stage, required this.home,
    required this.away, this.end, this.cup = '', this.minute, this.period, this.hs, this.as, this.ph, this.pa, this.channels = const [],
  });
  factory Game.fromJson(Map<String, dynamic> j) => Game(
        id: '${j['id']}',
        sport: Sport.values.asNameMap()[j['sport']] ?? Sport.football,
        league: '${j['league']}',
        cup: '${j['cup'] ?? ''}',
        start: DateTime.parse('${j['start']}').toLocal(),
        end: j['end'] == null ? null : DateTime.parse('${j['end']}').toLocal(),
        stage: Stage.values.asNameMap()[j['state']] ?? Stage.soon,
        minute: j['minute'] == null ? null : '${j['minute']}'.replaceAll("'", ''),
        period: (j['period'] as num?)?.toInt(),
        home: Team.fromJson(j['home'] as Map<String, dynamic>),
        away: Team.fromJson(j['away'] as Map<String, dynamic>),
        hs: (j['hs'] as num?)?.toInt(),
        as: (j['as'] as num?)?.toInt(),
        ph: (j['ph'] as num?)?.toInt(),
        pa: (j['pa'] as num?)?.toInt(),
        channels: [for (final c in j['channels'] as List? ?? const <Object>[]) '$c'],
      );
  final String id, league, cup;
  final Sport sport;
  final DateTime start;
  final DateTime? end;
  final Stage stage;
  final String? minute;
  final int? period, hs, as, ph, pa;
  final Team home, away;

  /// Channels that carry it, such as "bein:1", the best first.
  final List<String> channels;

  bool get scored => hs != null && as != null;

  /// By the clock when the scores are late: a match that should have begun is being played.
  Stage at(DateTime now) {
    if (stage != Stage.soon || now.isBefore(start)) return stage;
    final over = end ?? start.add(Duration(minutes: sport == Sport.basketball ? 160 : 125));
    return now.isBefore(over) ? Stage.live : Stage.done;
  }

  bool isLive(DateTime now) => const {Stage.live, Stage.half}.contains(at(now));
}

class League {
  const League(this.id, this.name, {this.order = 30, this.table = false});
  final String id, name;
  final int order;
  final bool table;
}

class GameDay {
  const GameDay({this.games = const [], this.leagues = const {}, this.checked});
  factory GameDay.fromJson(Map<String, dynamic> j) => GameDay(
        games: [for (final m in j['matches'] as List) Game.fromJson(m as Map<String, dynamic>)],
        leagues: {
          for (final e in (j['leagues'] as Map<String, dynamic>).entries)
            e.key: League(e.key, '${(e.value as Map)['name']}',
                order: ((e.value as Map)['order'] as num?)?.toInt() ?? 30, table: (e.value as Map)['table'] == true),
        },
        checked: j['checked'] == null ? null : DateTime.parse('${j['checked']}').toLocal(),
      );
  final List<Game> games;
  final Map<String, League> leagues;

  /// When the scores of the matches being played were read.
  final DateTime? checked;
}

class Placing {
  const Placing(this.place, this.team, {this.played = 0, this.won = 0, this.draw, this.lost = 0, this.diff, this.points = 0});
  final int place, played, won, lost;
  final int? draw, diff;
  final num points;
  final Team team;
}

class LeagueTable {
  const LeagueTable(this.name, this.groups);
  factory LeagueTable.fromJson(Map<String, dynamic> j) => LeagueTable('${j['name']}', [
        for (final g in j['groups'] as List)
          (
            '${(g as Map)['name']}',
            [
              for (final r in g['rows'] as List)
                if (r case final Map<String, dynamic> r)
                  Placing((r['pos'] as num?)?.toInt() ?? 0, Team.fromJson(r['team'] as Map<String, dynamic>),
                      played: (r['played'] as num?)?.toInt() ?? 0,
                      won: (r['won'] as num?)?.toInt() ?? 0,
                      draw: (r['draw'] as num?)?.toInt(),
                      lost: (r['lost'] as num?)?.toInt() ?? 0,
                      diff: (r['diff'] as num?)?.toInt(),
                      points: r['points'] as num? ?? 0),
            ]
          ),
      ]);
  final String name;
  final List<(String, List<Placing>)> groups;
}

enum Happening {
  goal('هدف'), own('هدف عكسي'), pen('هدف من ركلة جزاء'), miss('ركلة جزاء ضائعة'), yellow('بطاقة صفراء'), red('بطاقة حمراء'), sub('تبديل');

  const Happening(this.label);
  final String label;
  bool get scores => index < 3;
}

class GameEvent {
  const GameEvent(this.kind, {this.minute = '', required this.home, this.player = '', this.other = ''});
  final Happening kind;
  final String minute, player, other;
  final bool home;
}

/// Reads matches from our own server, which gathers scores and channels for everyone.
class MatchesClient {
  MatchesClient({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;
  static const address = '${AccountClient.server}/functions/v1/matches';

  Future<Map<String, dynamic>?> _get(Map<String, String> query) async {
    try {
      final r = await _http.get(Uri.parse(address).replace(queryParameters: query)).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  static String nameOf(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<GameDay?> day(DateTime d) async {
    final j = await _get({'day': nameOf(d), 'offset': '${DateTime(d.year, d.month, d.day, 12).timeZoneOffset.inMinutes}'});
    try {
      return j?['ready'] == true ? GameDay.fromJson(j!) : null;
    } catch (_) {
      return null;
    }
  }

  Future<LeagueTable?> table(String league) async {
    final j = await _get({'table': league});
    try {
      return j?['groups'] is List ? LeagueTable.fromJson(j!) : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<GameEvent>?> events(String game) async {
    final j = await _get({'match': game});
    if (j?['events'] is! List) return null;
    return [
      for (final e in j!['events'] as List)
        if (e is Map)
          if (Happening.values.asNameMap()[e['kind']] case final k?)
            GameEvent(k, minute: '${e['minute'] ?? ''}', home: e['side'] == 'home', player: '${e['player'] ?? ''}', other: '${e['other'] ?? ''}'),
    ];
  }

  void close() => _http.close();
}
