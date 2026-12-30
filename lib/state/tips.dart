import 'dart:async';

import '../data/account_client.dart';
import '../data/models.dart';
import 'app_state.dart';
import 'street.dart';

/// A title a friend told this viewer about.
class Tip {
  const Tip({required this.id, required this.from, required this.about, this.words = '', this.poster = '', this.seen = false});
  factory Tip.fromJson(Map<String, dynamic> j) {
    final a = j['about'] as Map<String, dynamic>;
    return Tip(
        id: '${j['id']}',
        from: Viewer.fromJson(j['from'] as Map<String, dynamic>),
        about: ShowAbout.fromJson(a),
        words: '${j['words'] ?? ''}',
        poster: '${a['poster'] ?? ''}',
        seen: j['seen'] == true);
  }
  final String id, words, poster;
  final Viewer from;
  final ShowAbout about;

  /// Watched already; only what the viewer thought of it is open.
  final bool seen;
}

/// What became of a title this viewer told a friend about.
class TipAnswer {
  const TipAnswer({required this.id, required this.who, required this.name, this.stars});
  factory TipAnswer.fromJson(Map<String, dynamic> j) => TipAnswer(
      id: '${j['id']}', who: Viewer.fromJson(j['who'] as Map<String, dynamic>), name: '${j['name'] ?? ''}', stars: (j['stars'] as num?)?.toInt());
  final String id, name;
  final Viewer who;
  final int? stars;
  String get text => stars == null ? '${who.name} شاف "$name" اللي رشحته إله' : '${who.name} انطى "$name" اللي رشحته $stars من 5';
}

/// Titles friends tell each other about.
class Tips {
  Tips(this.app);
  final AppState app;
  List<Tip> list = const [];
  List<TipAnswer> answers = const [];
  Timer? _timer;
  bool _telling = false;

  void start() {
    _timer?.cancel();
    unawaited(look());
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => unawaited(look()));
  }

  Future<void> look() async {
    if (!app.street.can) {
      if (list.isEmpty && answers.isEmpty) return;
      list = const [];
      answers = const [];
      return app.changed();
    }
    try {
      final r = await app.cloud.ask('tip_look') as Map<String, dynamic>;
      list = [for (final t in r['tips'] as List) Tip.fromJson(t as Map<String, dynamic>)];
      answers = [for (final a in r['answers'] as List) TipAnswer.fromJson(a as Map<String, dynamic>)];
      app.changed();
      await watched();
    } on AccountException {
      // Asked again soon; what was there stays.
    }
  }

  /// This subscription's own copy, or the title as TMDB knows it.
  Title titleOf(Tip t) {
    final mine = app.byKey(t.about.key) ?? app.inSource(t.about.wanted);
    if (mine.available) return mine;
    final a = t.about;
    return Title(
        kind: a.kind, id: a.tmdbId == null ? 'tip-${t.id}' : 'tmdb-${a.tmdbId}', key: a.key, name: a.name, rawName: a.name, poster: t.poster,
        year: a.year, tmdbId: a.tmdbId, available: false);
  }

  /// Null when it went out, or what to say.
  Future<String?> send(Title t, String poster, Iterable<String> friends, String words) async {
    try {
      final n = await app.cloud.ask('tip_send', {
        'friend_ids': friends.toList(),
        'tip_about': {
          'kind': t.kind.name, 'key': t.key, 'name': t.name, 'year': t.year, 'tmdb': t.tmdbId ?? app.census.idOf(t), //
          // A source's own picture would say where it comes from.
          'poster': poster.startsWith('https://image.tmdb.org/') ? poster : '',
        },
        'tip_words': words,
      });
      return n is num && n > 0 ? null : 'ما وصلت لأحد، تأكد من أصدقائك بالشارع';
    } on AccountException catch (e) {
      return e.problem.message;
    }
  }

  Future<void> _say(String id, String what, [int? stars]) async {
    try {
      await app.cloud.ask('tip_answer', {'tip_id': id, 'what': what, 'how_many': stars});
    } on AccountException {
      // It comes back with the next look.
    }
  }

  /// Takes one away. Its sender hears nothing of that.
  void drop(Tip t) {
    list = [for (final x in list) if (x.id != t.id) x];
    app.changed();
    unawaited(_say(t.id, 'gone'));
  }

  void rate(Tip t, int stars) {
    list = [for (final x in list) if (x.id != t.id) x];
    app.changed();
    unawaited(_say(t.id, 'seen', stars));
  }

  void told(TipAnswer a) {
    answers = [for (final x in answers) if (x.id != a.id) x];
    app.changed();
    unawaited(_say(a.id, 'told'));
  }

  /// Tells the friend once what he recommended has been watched to its end.
  Future<void> watched() async {
    if (_telling || list.isEmpty || app.client == null) return;
    _telling = true;
    try {
      for (final t in [...list]) {
        final mine = titleOf(t);
        if (t.seen || !mine.available || !app.watchedOf(mine).all) continue;
        await _say(t.id, 'seen');
        list = [
          for (final x in list)
            x.id == t.id ? Tip(id: x.id, from: x.from, about: x.about, words: x.words, poster: x.poster, seen: true) : x,
        ];
        app.changed();
      }
    } finally {
      _telling = false;
    }
  }
}
