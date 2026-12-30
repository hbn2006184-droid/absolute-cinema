import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' hide Category;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../core/place.dart';
import '../core/theme.dart';
import '../data/identity.dart';
import '../data/models.dart';
import '../data/xtream_client.dart';
import 'app_state.dart';

/// One title of the subscription, and which film it was found to be.
class Counted {
  const Counted(this.title, this.category, this.known, {this.wrong = false});
  final Title title;
  final String category;
  final Known known;

  /// The viewer looked at it and said it is another film.
  final bool wrong;
}

/// Finds out which film every title of the subscription really is, and how often that succeeds.
/// It only measures: no page uses what it finds. Everything it keeps is in a file of its own.
class Census extends ChangeNotifier {
  Census(this.app, {Database? db}) : _db = db;
  final AppState app;
  Database? _db;

  /// Players that are open now. The work waits for them.
  static int players = 0;

  static const _fine = {'number', 'poster', 'name', 'sound', 'people', 'language', 'famous', 'category'};

  /// Raised when the rules change: what was not found, or by a rule that changed, is looked at again.
  static const _rules = 3;
  static const _again = {'only', 'people', 'language', 'famous'};

  /// Prayers, matches, lessons and talk shows: TMDB hardly has them, and nobody looks for them by film.
  static final _noFilm = RegExp(r'quran|قر[اآ]ن|ufc|wwe|مصارعة|world cup|كاس العالم|كأس العالم|course|كورس|tv ?show|برامج|بودكاست|podcast|awards? shows?|kapil sharma show', caseSensitive: false);
  static bool film(Counted c) => c.known.sure || !_noFilm.hasMatch('${c.category} ${c.title.rawName}');
  final _refused = <String, int?>{};
  final _all = <String, Counted>{};
  String _source = '';
  bool running = false;
  String problem = '';
  int _run = 0, _failed = 0, silent = 0;
  DateTime _rest = DateTime(0), _tmdbAt = DateTime(0), _sourceAt = DateTime(0), _told = DateTime(0);

  Iterable<Counted> get counted => _all.values;
  int total(TitleKind k) => app.shelf(k).titles.length;
  int done(TitleKind k) => counted.where((c) => c.title.kind == k).length;
  int known(TitleKind k) => counted.where((c) => c.title.kind == k && c.known.sure).length;
  int others(TitleKind k) => counted.where((c) => c.title.kind == k && !film(c)).length;
  List<Counted> get unknown => [for (final c in counted) if (!c.known.sure && film(c)) c];

  Future<void> open() async {
    if (app.client == null || (_source == app.source && _db != null)) return;
    if (running) stop();
    _source = app.source;
    final db = _db ??= sqlite3.open(p.join((await Place.support()).path, 'identity.sqlite'));
    db.execute('CREATE TABLE IF NOT EXISTS known(source TEXT, grp TEXT, tmdb INTEGER, how TEXT, name TEXT, year INTEGER, poster TEXT, others INTEGER, '
        'wrong INTEGER DEFAULT 0, at INTEGER, PRIMARY KEY(source, grp))');
    if (!db.select('PRAGMA table_info(known)').any((r) => r['name'] == 'rules')) db.execute('ALTER TABLE known ADD COLUMN rules INTEGER DEFAULT 1');
    _all.clear();
    _refused.clear();
    final now = {for (final k in TitleKind.values) for (final t in app.shelf(k).titles) t.key: t};
    for (final r in db.select('SELECT * FROM known WHERE source = ?', [_source])) {
      final t = now[r['grp']];
      if (t == null) continue;
      if (r['wrong'] == 1) _refused[t.key] = r['tmdb'] as int?;
      if ((r['rules'] as int) < _rules && (r['tmdb'] == null || r['wrong'] == 1 || ((r['rules'] as int) < 2 && _again.contains(r['how'])))) continue;
      _all[t.key] = Counted(t, _category(t),
          Known(r['tmdb'] as int?, r['how'] as String, name: r['name'] as String, year: r['year'] as int?, poster: r['poster'] as String, others: r['others'] as int),
          wrong: r['wrong'] == 1);
    }
    notifyListeners();
  }

  String _category(Title t) => {for (final v in app.versions(t)) app.shelf(t.kind).categoryNames[v.categoryId] ?? ''}.where((c) => c.isNotEmpty).join('، ');

  /// What all copies of a title say together.
  Title _whole(Title t) {
    final all = app.versions(t);
    final id = all.map((v) => v.tmdbId).nonNulls.firstOrNull, pictured = all.where((v) => Recogniser.pictureOf(v.poster) != null).firstOrNull;
    return Title(
        kind: t.kind, id: t.id, key: t.key, name: t.name, rawName: t.rawName, poster: (pictured ?? t).poster, year: t.year, categoryId: t.categoryId, tmdbId: id, ext: t.ext);
  }

  /// Waits for its turn, so that neither TMDB nor the source is asked too often.
  Future<void> _turn(bool source) async {
    final now = DateTime.now(), before = source ? _sourceAt : _tmdbAt;
    final mine = before.isAfter(now) ? before : now, next = mine.add(Duration(milliseconds: source ? 450 : 55));
    source ? _sourceAt = next : _tmdbAt = next;
    await Future<void>.delayed(mine.difference(now));
  }

  Future<void> start() async {
    await open();
    final db = app.tmdb;
    if (running || db == null || app.client == null) return;
    running = true;
    problem = '';
    final run = ++_run;
    notifyListeners();
    // In no order, so the part that is done tells of the whole from the first minutes.
    final left = [for (final k in TitleKind.values) for (final t in app.shelf(k).titles) if (!_all.containsKey(t.key)) t]..shuffle();
    Future<void> work() async {
      while (left.isNotEmpty && run == _run) {
        while (players > 0 && run == _run) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        if (run != _run) return;
        await _count(left.removeLast(), db.ask, run);
      }
    }

    await Future.wait([for (var i = 0; i < 8; i++) work()]);
    if (run != _run) return;
    running = false;
    notifyListeners();
  }

  Future<void> _count(Title t, Ask ask, int run) async {
    final client = app.client, category = _category(t);
    var later = false;
    final me = Recogniser((path, query) async {
      await _turn(false);
      return ask(path, query);
    }, about: (t) async {
      if (client == null || DateTime.now().isBefore(_rest)) {
        later = true;
        return null;
      }
      await _turn(true);
      try {
        final d = await client.details(t);
        _failed = 0;
        return d;
      } on XtreamException catch (e) {
        if (e.problem == XtreamProblem.badReply) return null;
        later = true;
        silent++;
        // A source that stops answering is left alone for a while.
        if (++_failed >= 5) _rest = DateTime.now().add(const Duration(minutes: 5));
        return null;
      }
    });
    for (;;) {
      try {
        final k = await me.know(_whole(t), category: category);
        if (run != _run) return;
        problem = '';
        final wrong = k.sure && _refused[t.key] == k.tmdb;
        _all[t.key] = Counted(t, category, k, wrong: wrong);
        // What waits for the source is asked again next time.
        if (!later || k.sure) _keep(t, k, wrong: wrong);
        _tell();
        return;
      } catch (_) {
        if (run != _run) return;
        problem = 'النت أو TMDB ما يجاوب، يعيد وحده';
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 15));
        if (run != _run) return;
      }
    }
  }

  void _keep(Title t, Known k, {bool wrong = false}) => _db?.execute('INSERT OR REPLACE INTO known VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [_source, t.key, k.tmdb, k.how, k.name, k.year, k.poster, k.others, wrong ? 1 : 0, DateTime.now().millisecondsSinceEpoch, _rules]);

  void _tell() {
    final now = DateTime.now();
    if (now.difference(_told) < const Duration(seconds: 1)) return;
    _told = now;
    notifyListeners();
  }

  void stop() {
    _run++;
    running = false;
    problem = '';
    notifyListeners();
  }

  void mark(Counted c, bool wrong) {
    _all[c.title.key] = Counted(c.title, c.category, c.known, wrong: wrong);
    _keep(c.title, c.known, wrong: wrong);
    notifyListeners();
  }

  /// For a picture and for tests.
  @visibleForTesting
  void pose(List<Counted> list, {bool on = false}) {
    _source = app.source;
    _db ??= sqlite3.openInMemory();
    _all.addAll({for (final c in list) c.title.key: c});
    running = on;
  }

  /// Names and categories only: nothing of the source, its address or its login.
  String report({int most = 400}) {
    final b = StringBuffer('Absolute Cinema $appVersion\n');
    for (final k in TitleKind.values) {
      final how = <String, int>{};
      for (final c in counted.where((c) => c.title.kind == k)) {
        how[c.known.how] = (how[c.known.how] ?? 0) + 1;
      }
      final sorted = how.entries.toList()..sort((a, b) => b.value - a.value);
      b.writeln('${k.name}: ${total(k)} titles, ${done(k)} looked at, ${known(k)} known (${percent(k)}), ${others(k)} no film | ${sorted.map((e) => '${e.key} ${e.value}').join(', ')}');
    }
    if (silent > 0) b.writeln('source silent: $silent');
    final wrong = counted.where((c) => c.wrong).toList();
    b.writeln('\nWRONG ${wrong.length}');
    for (final c in wrong) {
      b.writeln('${_line(c)} => ${c.known.name} ${c.known.year ?? ''} #${c.known.tmdb} ${c.known.how}');
    }
    final none = unknown..shuffle(Random(7));
    b.writeln('\nUNKNOWN ${none.length}');
    for (final c in none.take(most)) {
      b.writeln('${_line(c)} | ${c.known.how} ${c.known.others}${Recogniser.pictureOf(_whole(c.title).poster) == null ? '' : ' P'}');
    }
    // How a sample was told, to look for faults without the viewer.
    final told = [for (final c in counted) if (c.known.sure && !c.wrong && _fine.contains(c.known.how) && c.known.how != 'number') c]..shuffle(Random(7));
    b.writeln('\nKNOWN, some of them');
    for (final c in told.take(most ~/ 2)) {
      b.writeln('${_line(c)} => ${c.known.name} ${c.known.year ?? ''} ${c.known.how}');
    }
    return '$b';
  }

  static String _line(Counted c) => '${c.title.kind.name[0]} | ${c.title.rawName.isEmpty ? c.title.name : c.title.rawName} | ${c.category}';
  String percent(TitleKind k) {
    final all = done(k) - others(k);
    return all <= 0 ? '0%' : '${(known(k) * 100 / all).toStringAsFixed(1)}%';
  }

  @override
  void dispose() {
    _run++;
    _db?.dispose();
    super.dispose();
  }
}
