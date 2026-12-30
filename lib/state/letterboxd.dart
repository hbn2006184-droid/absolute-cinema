import '../data/grouping.dart';
import 'dart:async';

import '../data/identity.dart';
import '../data/letterboxd_client.dart';
import '../data/models.dart';
import '../data/tmdb_client.dart';
import 'app_state.dart';

/// The viewer's own Letterboxd and their friends', read from public feeds.
class Letterboxd {
  Letterboxd(this.app, {LetterboxdClient? client}) : _client = client ?? LetterboxdClient() {
    _load();
  }
  final AppState app;
  final LetterboxdClient _client;

  List<Member> members = const [];
  bool busy = false;
  String? problem;
  DateTime? checkedAt;
  final _byKey = <String, List<(Member, LoggedFilm)>>{};
  final _byTmdb = <int, List<(Member, LoggedFilm)>>{};
  List<(Member, LoggedFilm)> _friends = const [];

  Member? get me => members.where((m) => m.me).firstOrNull;
  List<Member> get friends => members.where((m) => !m.me).toList();

  void _load() {
    members = app.store.members();
    _byKey.clear();
    _byTmdb.clear();
    final friends = <(Member, LoggedFilm)>[];
    for (final m in members) {
      for (final f in app.store.loggedFilms(m.name)) {
        if (f.wanted) continue;
        (_byKey[f.key] ??= []).add((m, f));
        if (f.tmdbId case final id?) (_byTmdb[id] ??= []).add((m, f));
        if (!m.me) friends.add((m, f));
      }
    }
    friends.sort((a, b) => (b.$2.at ?? DateTime(1900)).compareTo(a.$2.at ?? DateTime(1900)));
    _friends = friends;
  }

  /// Accounts added on another device.
  void reload() {
    _load();
    unawaited(refresh());
  }

  static Title _asTitle(LoggedFilm f) => Title(
      kind: TitleKind.movie,
      id: f.tmdbId == null ? 'letterboxd-${f.key}' : 'tmdb-${f.tmdbId}',
      key: titleKey(TitleKind.movie, f.name, f.year),
      name: f.name,
      rawName: f.name,
      poster: f.poster,
      year: f.year,
      tmdbId: f.tmdbId,
      available: false);

  /// What friends watched lately, one card a film, with everyone who logged it.
  List<(Title, List<(Member, LoggedFilm)>)> recent({required bool onlyMine}) {
    final out = <String, (Title, List<(Member, LoggedFilm)>)>{};
    for (final e in _friends) {
      final seen = out[e.$2.key];
      if (seen != null) {
        if (!seen.$2.any((x) => x.$1.name == e.$1.name)) seen.$2.add(e);
        continue;
      }
      if (out.length >= 40) continue;
      final t = app.inSource(_asTitle(e.$2));
      if (t.available || !onlyMine) out[e.$2.key] = (t, [e]);
    }
    return out.values.toList();
  }

  /// Everyone's rating of a film, the viewer's own first.
  List<(Member, LoggedFilm)> about(Title t, Details d) {
    if (t.kind != TitleKind.movie || members.isEmpty) return const [];
    final year = d.year ?? t.year;
    final found = <String, (Member, LoggedFilm)>{};
    void take(List<(Member, LoggedFilm)>? list) {
      for (final e in list ?? const <(Member, LoggedFilm)>[]) {
        found[e.$1.name] ??= e;
      }
    }

    if (d.tmdbId ?? t.tmdbId case final id?) take(_byTmdb[id]);
    for (final name in {t.name, d.originalName}) {
      if (name.isEmpty) continue;
      for (final y in year == null ? const <int?>[null] : [year, year - 1, year + 1]) {
        take(_byKey[LoggedFilm.keyOf(name, y)]);
      }
    }
    return found.values.toList()..sort((a, b) => a.$1.me == b.$1.me ? 0 : (a.$1.me ? -1 : 1));
  }

  /// The viewer's own films that this subscription does not have, looked for by their numbers.
  List<Title> missing({required bool wanted}) {
    final mine = me;
    if (mine == null) return const [];
    return [
      for (final f in app.store.loggedFilms(mine.name))
        if (f.wanted == wanted)
          if (app.inSource(_asTitle(f)) case final t when !t.available) t,
    ];
  }

  /// How many films still wait for their number.
  int waiting = 0;
  bool _numbering = false;

  /// An export file tells only names and years. Each film gets its TMDB number once, and then is looked for by it.
  /// Marks follow by themselves, so nobody has to bring the file again.
  Future<void> numbered() async {
    apply();
    app.changed();
    final db = app.tmdb;
    if (_numbering || db == null) return;
    _numbering = true;
    final all = <String, LoggedFilm>{
      for (final m in members)
        for (final f in app.store.loggedFilms(m.name))
          if (f.tmdbId == null && f.year != null) f.key: f,
    };
    final left = [for (final e in all.entries) if (!app.store.triedFilm(e.key)) e.value];
    waiting = left.length;
    if (waiting > 0) app.changed();
    final finder = Recogniser(db.ask);
    var offline = false, found = 0;
    Future<void> work() async {
      while (left.isNotEmpty && !offline) {
        final f = left.removeLast();
        try {
          final k = await finder.know(Title(kind: TitleKind.movie, id: f.key, key: f.key, name: f.name, rawName: '${f.name} (${f.year})', year: f.year));
          app.store.numberFilm(f.key, k.tmdb, k.poster.isEmpty ? '' : TmdbClient.image(k.poster, 'w342'));
          if (k.sure) found++;
        } catch (_) {
          offline = true;
          return;
        }
        waiting--;
        if (waiting % 25 == 0) app.changed();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) work()]);
    _numbering = false;
    waiting = 0;
    if (found > 0) {
      _load();
      apply();
    }
    app.changed();
  }

  /// Adds a member once their feed answers. Returns what went wrong, if anything.
  Future<String?> add(String text, {required bool me}) async {
    final name = LetterboxdClient.memberIn(text);
    if (name == null) return 'اكتب اسم الحساب بالإنكليزي، مثل اللي يطلع بالرابط بعد letterboxd.com/';
    if (members.any((m) => m.name == name)) return 'هذا الحساب مضاف من قبل';
    try {
      final (shown, films) = await _client.member(name);
      if (me) {
        if (this.me case final old?) app.store.removeMember(old.name);
      }
      app.store.saveMember(name, shown, me: me);
      app.store.logFilms(name, films);
    } on LetterboxdException catch (e) {
      return e.problem.message;
    }
    _load();
    apply();
    app.changed();
    return null;
  }

  void remove(Member m) {
    app.store.removeMember(m.name);
    _load();
    app.changed();
  }

  Future<void> refresh() async {
    if (busy || members.isEmpty) return;
    busy = true;
    problem = null;
    app.changed();
    for (final m in members) {
      try {
        final (shown, films) = await _client.member(m.name);
        app.store
          ..saveMember(m.name, shown, me: m.me)
          ..logFilms(m.name, films);
      } on LetterboxdException catch (e) {
        problem ??= '${m.shown}: ${e.problem.message}';
      }
    }
    busy = false;
    checkedAt = DateTime.now();
    _load();
    apply();
    app.changed();
  }

  /// Takes in an export file. Returns how many films it held and how many of them the source has.
  (int, int) take(List<int> bytes, String fileName) {
    final films = LetterboxdClient.parseExport(bytes, fileName);
    app.store.logFilms(me!.name, films);
    _load();
    unawaited(numbered());
    return (films.length, films.where((f) => app.inSource(_asTitle(f)).available).length);
  }

  /// Marks what the viewer logged as watched, and puts their watchlist in the list here.
  /// Each film is done once, so a mark the viewer removes stays removed.
  void apply() {
    final mine = me;
    if (mine == null || app.client == null || app.movies.titles.isEmpty) return;
    final source = app.source;
    final done = app.store.appliedFilms(source);
    final now = <(String, bool)>[];
    for (final f in app.store.loggedFilms(mine.name)) {
      if (done.contains((f.key, f.wanted))) continue;
      final t = app.inSource(_asTitle(f));
      if (!t.available) continue;
      now.add((f.key, f.wanted));
      if (f.wanted) {
        if (!app.watchedOf(t).all) app.store.setInMyList(source, t.key, true);
      } else if (!app.watchedOf(t).all) {
        app.store.addSeen(source, t.key, 0, 0, at: f.at);
      }
    }
    if (now.isEmpty) return;
    app.store.markApplied(source, now);
    app.reloadPersonal();
  }
}
