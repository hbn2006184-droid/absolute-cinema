import 'dart:async';
import 'dart:convert';

import 'package:cinema_phone/cinema_phone.dart';

import '../data/matches_client.dart';
import '../data/models.dart';
import '../data/sports.dart';
import '../data/store.dart';
import 'app_state.dart';

/// A channel of the viewer's own subscription that shows a match.
class Hall {
  const Hall(this.id, this.group, {this.sure = true});
  final String id;

  /// Every quality of the channel the source has, best first.
  final ChannelGroup group;

  /// False when the number is not announced yet, or nothing says it is the Arabic one.
  final bool sure;
  String get label => hallName(id);
  bool get english => id.startsWith('bein:en');
}

String hallName(String id) {
  final [network, rest] = id.split(':');
  if (network == 'thmanyah') return rest == 'any' ? 'ثمانية' : 'ثمانية $rest';
  if (rest == '4k') return 'beIN 4K';
  final m = RegExp(r'^(max|xtra|en)?(\d)$').firstMatch(rest);
  return m == null ? 'beIN' : 'beIN ${m[1] == null ? '' : '${m[1]!.toUpperCase()} '}${m[2]}';
}

/// Matches of a few days, the viewer's teams, and where to watch.
class Matches {
  Matches(this.app, {MatchesClient? client}) : client = client ?? MatchesClient() {
    _readTeams();
  }
  final AppState app;
  final MatchesClient client;

  static DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Set by tests, so a picture shows the same moment each time.
  static DateTime Function() clock = DateTime.now;
  static DateTime get now => clock();

  /// Tests of pages allow no timers of their own.
  static bool still = false;

  // Days

  final _days = <DateTime, GameDay>{};
  final _tables = <String, (LeagueTable, DateTime)>{};
  final _busy = <DateTime>{};
  bool failed = false;
  GameDay? on(DateTime day) => _days[dayOf(day)];
  void pose(DateTime day, GameDay d) => _days[dayOf(day)] = d;
  void poseTable(String id, LeagueTable t) => _tables[id] = (t, DateTime(2100));

  Future<void> load(DateTime day) async {
    final d = dayOf(day);
    if (!_busy.add(d)) return;
    final got = await client.day(d);
    _busy.remove(d);
    failed = got == null;
    if (got != null) _days[d] = got;
    app.changed();
    if (got != null) unawaited(remind());
  }

  Future<LeagueTable?> table(String id) async {
    if (_tables[id] case (final t, final at) when now.difference(at).inHours < 3) return t;
    final t = await client.table(id);
    if (t != null) _tables[id] = (t, now);
    return t ?? _tables[id]?.$1;
  }

  LeagueTable? tableNow(String id) => _tables[id]?.$1;

  Game? find(String id) => _days.values.expand((d) => d.games).where((g) => g.id == id).firstOrNull;

  /// Reads the day again while someone looks at it and something can change.
  Timer? _timer;
  int _watching = 0;
  DateTime _shown = dayOf(DateTime.now());
  void look(DateTime day) {
    _shown = dayOf(day);
    unawaited(load(day));
  }

  void watch() {
    if (++_watching > 1) return;
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      final d = _days[_shown];
      final n = now;
      if (d == null || d.games.any((g) => g.isLive(n) || (g.stage == Stage.soon && g.start.difference(n).inMinutes.abs() < 3))) {
        unawaited(load(_shown));
      } else {
        app.changed(); // The countdowns move.
      }
    });
  }

  void unwatch() {
    if (--_watching > 0) return;
    _watching = 0;
    _timer?.cancel();
    _timer = null;
  }

  // The viewer's teams

  List<Team> teams = const [];
  void _readTeams() {
    try {
      teams = [for (final t in jsonDecode(app.store.setting('sports_teams') ?? '[]') as List) Team.fromJson(t as Map<String, dynamic>)];
    } catch (_) {
      teams = const [];
    }
  }

  bool get asked => app.store.setting('sports_asked') != null;
  void answered() {
    app.store.setSetting('sports_asked', '1');
    app.changed();
  }

  bool mine(Game g) => teams.contains(g.home) || teams.contains(g.away);
  void toggle(Team t) {
    teams = teams.contains(t) ? teams.where((x) => x != t).toList() : [...teams, t];
    app.store.setSetting('sports_teams', jsonEncode([for (final t in teams) t.toJson()]));
    app.changed();
    unawaited(remind());
  }

  bool get hidden => app.store.setting('sports_hidden') == '1';
  void hide(bool v) {
    app.store.setSetting('sports_hidden', v ? '1' : '0');
    app.changed();
  }

  // Where to watch

  Map<String, List<ChannelGroup>> _halls = const {};
  List<ChannelGroup>? _from;
  Map<String, List<ChannelGroup>> get halls {
    if (!identical(_from, app.groups)) {
      _from = app.groups;
      _halls = sportsIn(app.groups, {for (final c in app.categories) c.id: c.name});
    }
    return _halls;
  }

  Map<String, String> get _picked {
    try {
      return {for (final e in (jsonDecode(app.store.setting('sports_pick') ?? '{}') as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return const {};
    }
  }

  /// The viewer says which channel [id] really is. Null goes back to what the app finds.
  void pick(String id, ChannelGroup? g) {
    final all = {..._picked};
    g == null ? all.remove(id) : all[id] = g.key;
    app.store.setSetting('sports_pick', jsonEncode(all));
    app.changed();
  }

  Hall? hall(String id) {
    if (_picked[id] case final key?) {
      if (app.groups.where((g) => g.key == key).firstOrNull case final g?) return Hall(id, g);
    }
    final list = halls[id];
    if (list == null || list.isEmpty) return null;
    final name = app.categories;
    bool sure(ChannelGroup g) {
      final c = g.variants.first.channel;
      return sportsChannel(c.name, category: name.where((x) => x.id == c.categoryId).firstOrNull?.name ?? '')?.sure ?? false;
    }

    final best = list.where(sure).toList();
    final from = best.isEmpty ? list : best;
    // The same channel often stands in several lists of the source, once for each quality.
    final variants = [for (final g in from) ...g.variants];
    final order = {for (final (i, v) in variants.indexed) v: i};
    variants.sort((a, b) => a.quality != b.quality ? b.quality.index - a.quality.index : order[a]! - order[b]!);
    return Hall(id, ChannelGroup(key: from.first.key, name: hallName(id), logo: from.first.logo, variants: variants), sure: best.isNotEmpty);
  }

  /// Channels of this match the subscription really has.
  List<Hall> hallsOf(Game g) => [
        for (final id in g.channels)
          if (id != 'thmanyah:any') ...[
            if (hall(id) case final h?) h,
          ] else
            for (var n = 1; n < 4; n++)
              if (hall('thmanyah:$n') case final h?) Hall(h.id, h.group, sure: false),
      ];

  // What to show first

  /// The match for the big ticket: the viewer's own, then what is being played, then what comes next.
  Game? first(List<Game> games) {
    final n = now;
    int order(Game g) => _days.values.map((d) => d.leagues[g.league]?.order).nonNulls.firstOrNull ?? 30;
    int score(Game g) =>
        (g.isLive(n) ? 1000 : g.at(n) == Stage.soon ? 400 : 0) + (mine(g) ? 500 : 0) + (g.channels.isNotEmpty ? 120 : 0) - order(g);
    final open = games.where((g) => g.isLive(n) || g.at(n) == Stage.soon).toList();
    if (open.isEmpty) return null;
    open.sort((a, b) {
      final s = score(b).compareTo(score(a));
      return s != 0 && (a.isLive(n) || b.isLive(n) || mine(a) != mine(b)) ? s : a.start != b.start ? a.start.compareTo(b.start) : s;
    });
    return open.first;
  }

  // Reminders

  static const early = Duration(minutes: 10);
  Game? due;
  final _told = <String>{};
  Timer? _bell;

  /// Android tells about the viewer's teams even when the app is closed. A computer tells while the app is open.
  Future<void> remind() async {
    final n = now;
    final next = [
      for (final d in _days.values)
        for (final g in d.games)
          if (mine(g) && g.stage == Stage.soon && g.start.isAfter(n)) g,
    ];
    if (CinemaPhone.here) {
      await CinemaPhone.remind([
        for (final g in next.take(40))
          (key: 'match:${g.id}', title: '${g.home.name} × ${g.away.name}', text: reminderOf(g), at: g.start.subtract(early)),
      ]);
      return;
    }
    if (still) return;
    _bell ??= Timer.periodic(const Duration(seconds: 30), (_) => _ring());
  }

  void _ring() {
    final n = now;
    for (final d in _days.values) {
      for (final g in d.games) {
        final left = g.start.difference(n);
        if (mine(g) && g.stage == Stage.soon && left <= early && !left.isNegative && _told.add(g.id)) {
          due = g;
          app.changed();
        }
      }
    }
    if (due case final g? when n.isAfter(g.start.add(const Duration(minutes: 3)))) hush();
  }

  void hush() {
    due = null;
    app.changed();
  }

  /// Today and tomorrow, so reminders are ready before the page is ever opened.
  Future<void> start() async {
    if (teams.isEmpty) return;
    await load(now);
    await load(now.add(const Duration(days: 1)));
  }
}

String reminderOf(Game g) =>
    'تبدأ المباراة بعد 10 دقائق${g.channels.isEmpty ? '' : ' على ${hallName(g.channels.first)}'}';

/// The same reminders, made while the app is closed.
Future<void> remindFrom(Store store) async {
  if (!CinemaPhone.here) return;
  final teams = <String>{};
  try {
    for (final t in jsonDecode(store.setting('sports_teams') ?? '[]') as List) {
      teams.add('${(t as Map)['id']}');
    }
  } catch (_) {
    return;
  }
  if (teams.isEmpty) return;
  final client = MatchesClient();
  final now = DateTime.now();
  final out = <({String key, String title, String text, DateTime at})>[];
  for (final d in [now, now.add(const Duration(days: 1))]) {
    for (final g in (await client.day(d))?.games ?? const <Game>[]) {
      if ((teams.contains(g.home.id) || teams.contains(g.away.id)) && g.stage == Stage.soon && g.start.isAfter(now)) {
        out.add((key: 'match:${g.id}', title: '${g.home.name} × ${g.away.name}', text: reminderOf(g), at: g.start.subtract(Matches.early)));
      }
    }
  }
  client.close();
  if (out.isNotEmpty) await CinemaPhone.remind(out);
}
