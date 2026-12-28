import 'dart:async';
import 'dart:math';

import '../data/account_client.dart';
import '../data/models.dart';
import '../sync/pretend.dart';
import 'app_state.dart';

/// What a film is, said so that another subscription can find its own copy. Never where it comes from.
class ShowAbout {
  const ShowAbout({required this.kind, required this.key, required this.name, this.year, this.tmdbId, this.season = 0, this.episode = 0,
      this.seconds = 0, this.rate = 1, this.waits = false});
  factory ShowAbout.fromJson(Map<String, dynamic> j) => ShowAbout(
      kind: j['kind'] == 'series' ? TitleKind.series : TitleKind.movie,
      key: '${j['key'] ?? ''}',
      name: '${j['name'] ?? ''}',
      year: (j['year'] as num?)?.toInt(),
      tmdbId: (j['tmdb'] as num?)?.toInt(),
      season: (j['season'] as num?)?.toInt() ?? 0,
      episode: (j['episode'] as num?)?.toInt() ?? 0,
      seconds: (j['seconds'] as num?)?.toDouble() ?? 0,
      rate: ((j['rate'] as num?)?.toDouble() ?? 1).clamp(.25, 4),
      waits: j['waits'] == true);
  final TitleKind kind;
  final String key, name;
  final int? year, tmdbId;
  final int season, episode;

  /// How long the copy is, and how fast it is being played.
  final double seconds, rate;

  /// The film is only loading; nobody stopped it.
  final bool waits;

  Map<String, Object?> toJson() => {
        'kind': kind.name, 'key': key, 'name': name, 'year': year, 'tmdb': tmdbId, //
        'season': season, 'episode': episode, 'seconds': seconds, 'rate': rate, 'waits': waits,
      };

  /// The same words for a search in this device's own library.
  Title get wanted => Title(kind: kind, id: '', key: key, name: name, rawName: name, year: year, tmdbId: tmdbId, available: false);
}

/// A film being played somewhere: where it was at a moment of the server's clock.
class Show {
  const Show({required this.item, required this.about, required this.pos, required this.at, required this.playing});
  factory Show.fromJson(Map<String, dynamic> j) => Show(
      item: j['item'] as String,
      about: ShowAbout.fromJson(j['about'] as Map<String, dynamic>),
      pos: (j['pos'] as num).toDouble(),
      at: (j['at'] as num).toDouble(),
      playing: j['playing'] as bool);

  /// Changes with the film, the episode and the copy.
  final String item;
  final ShowAbout about;
  final double pos, at;
  final bool playing;

  /// Where the film is at [now] on the server's clock.
  double placeAt(double now) => playing ? pos + max(0, now - at) * about.rate : pos;
}

class Viewer {
  const Viewer({required this.id, required this.name, required this.avatar, this.ready = true});
  factory Viewer.fromJson(Map<String, dynamic> j) =>
      Viewer(id: '${j['id']}', name: '${j['name'] ?? ''}', avatar: '${j['avatar'] ?? ''}', ready: j['ready'] as bool? ?? true);
  final String id, name, avatar;

  /// In his seat with the film before him, not still on the way in.
  final bool ready;

  @override
  bool operator ==(Object other) => other is Viewer && other.id == id && other.ready == ready;
  @override
  int get hashCode => Object.hash(id, ready);
}

/// A friend's cinema.
class Neighbour extends Viewer {
  const Neighbour({required super.id, required super.name, required super.avatar, this.show, this.seats = const [], this.last = ''});
  factory Neighbour.fromJson(Map<String, dynamic> j) => Neighbour(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      avatar: '${j['avatar'] ?? ''}',
      show: j['show'] == null ? null : Show.fromJson(j['show'] as Map<String, dynamic>),
      seats: viewers(j['seats']),
      last: '${j['last'] ?? ''}');
  final Show? show;
  final List<Viewer> seats;

  /// The last film shown there.
  final String last;
}

List<Viewer> viewers(Object? list) => [for (final v in list as List? ?? const []) Viewer.fromJson(v as Map<String, dynamic>)];

/// The server's clock, learned from the quickest answers.
class ServerClock {
  static double here() => DateTime.now().microsecondsSinceEpoch / 1e6;
  final _seen = <(double, double)>[];
  double get now => here() + ahead;
  double get ahead => _seen.isEmpty ? 0 : _seen.reduce((a, b) => a.$1 <= b.$1 ? a : b).$2;

  /// [sent] and [back] are this device's times around an answer that says [server].
  void learn(double sent, double back, double server) {
    _seen.add((back - sent, server - (sent + back) / 2));
    if (_seen.length > 30) _seen.removeAt(0);
  }
}

/// The viewer's cinema and those of his friends.
class Street {
  Street(this.app);
  final AppState app;

  /// Set by tests of pages, which have no server.
  static bool posed = false;
  final clock = ServerClock();
  String code = '';
  bool open = true;
  List<Neighbour>? friends;
  AccountProblem? problem;
  Timer? _timer;

  /// A made-up friend, for trying all this alone.
  Pretend? pretend;
  bool pretending = false;

  /// Lets him in or sends him away. False when no film of the library could be opened for him.
  Future<bool> tryAlone(bool on) async {
    if (!on) {
      pretend = null;
      await look();
      return true;
    }
    pretending = true;
    app.changed();
    pretend = await Pretend.open(app);
    pretending = false;
    await look();
    return pretend != null;
  }

  bool get can => app.cloud.signedIn;

  Future<Map<String, dynamic>> _ask(String what, [Map<String, Object?> about = const {}]) async {
    final sent = ServerClock.here();
    final r = await app.cloud.ask(what, about) as Map<String, dynamic>? ?? const {};
    if (r['now'] case final num n) clock.learn(sent, ServerClock.here(), n.toDouble());
    return r;
  }

  /// Tells the street who this is, and brings back his code.
  Future<void> _settle({bool? door}) async {
    final r = await _ask('street_me', {
      'my_name': app.profileName.isEmpty ? 'صديقك' : app.profileName,
      'my_avatar': app.avatar,
      if (door != null) 'my_door': door,
    });
    code = r['code'] as String;
    open = r['open'] as bool;
  }

  Future<void> look() async {
    if (!can) return;
    try {
      if (code.isEmpty) await _settle();
      final r = await _ask('street_look');
      friends = [
        if (pretend case final p?) p.neighbour(clock.ahead),
        for (final f in r['friends'] as List) Neighbour.fromJson(f as Map<String, dynamic>),
      ];
      problem = null;
    } on AccountException catch (e) {
      problem = e.problem;
    }
    app.changed();
  }

  /// Looks again and again while the page is open.
  void watch() {
    code = ''; // The name or the picture may have changed since.
    unawaited(look());
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => unawaited(look()));
  }

  void unwatch() => _timer?.cancel();

  /// A closed door shows nobody what is played here, and lets nobody in.
  Future<void> door(bool open) async {
    try {
      await _settle(door: open);
    } on AccountException catch (e) {
      problem = e.problem;
    }
    app.changed();
  }

  /// Null when it went well, or what to say.
  Future<String?> add(String friend) async {
    try {
      if (code.isEmpty) await _settle();
      final r = await _ask('street_add', {'friend_code': friend});
      switch (r['problem']) {
        case 'unknown':
          return 'ماكو أحد بهذا الكود، تأكد منه';
        case 'self':
          return 'هذا كودك إنت، اكتب كود صديقك';
        case 'full':
          return 'وصلتوا لأكثر عدد من الأصدقاء';
      }
      await look();
      return null;
    } on AccountException catch (e) {
      return e.problem.message;
    }
  }

  Future<void> drop(String friend) async {
    if (friend == Pretend.id) return unawaited(tryAlone(false));
    try {
      await _ask('street_drop', {'friend_id': friend});
    } on AccountException catch (e) {
      problem = e.problem;
    }
    await look();
  }

  // From the players

  Future<Map<String, dynamic>> show(String item, ShowAbout about, double pos, bool playing) async {
    final r = await _ask(
        'show_beat', {'show_item': item, 'show_about': about.toJson(), 'show_pos': pos, 'show_at': clock.now, 'show_playing': playing});
    return pretend?.join(item, r) ?? r;
  }

  Future<void> close() => _ask('show_beat', {'show_item': '', 'show_about': null, 'show_pos': 0, 'show_at': 0, 'show_playing': false});
  Future<void> print(String item, double start, String codes) {
    pretend?.heard();
    return _ask('show_print', {'show_item': item, 'print_start': start, 'print_codes': codes});
  }

  Future<Map<String, dynamic>> sit(String host, {required bool ready, required bool wants}) async {
    if (host == Pretend.id) {
      final me = Viewer(id: 'me', name: app.profileName.isEmpty ? 'أنت' : app.profileName, avatar: app.avatar);
      return pretend?.sit(me, clock.ahead, ready: ready, wants: wants) ?? const {'closed': true};
    }
    return _ask('seat_beat', {'host_id': host, 'seat_ready': ready, 'seat_wants': wants});
  }

  Future<void> leave(String host) async {
    if (host != Pretend.id) await _ask('seat_leave', {'host_id': host});
  }
}
