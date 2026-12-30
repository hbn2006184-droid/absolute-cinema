import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart' hide Category;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../core/place.dart';
import '../core/theme.dart';
import '../data/account_client.dart';
import '../data/finder.dart' show wordsOf;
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

/// What one row of the file says.
typedef _Row = ({String key, int? tmdb, String how, String name, int? year, String poster, int others, bool wrong, int rules, int at, List<String> names});

/// Finds out which film every title of the subscription really is, quietly, while nothing plays. Pages ask it before they say
/// that a film is not in the subscription; when it does not know, they look by name as before. All it keeps is in a file of its own.
class Census extends ChangeNotifier {
  Census(this.app, {Database? db, http.Client? client})
      : _db = db,
        _given = db != null,
        _http = client;
  bool _given;

  /// Where the file is, for tests.
  @visibleForTesting
  static String? folder;

  @visibleForTesting
  Future<void> openWith(Database db) {
    _given = true;
    _db = db;
    return open();
  }
  final http.Client? _http;

  /// Turned off from the server when something goes wrong with it. The last answer holds while the server can't be asked.
  bool get on => !(_off ??= app.store.setting('identity_off') == '1');
  bool? _off;

  /// So far only on computers: a list of forty thousand titles is a long work for a phone.
  static bool here = Platform.isWindows;

  /// Its page is for whoever looks after the app.
  bool get shown => app.store.setting('census_page') != null;

  /// Slower while nobody looks at its page.
  bool gentle = true;
  final _rows = <String, _Row>{};
  final _byId = <int, List<String>>{}, _byName = <String, int>{};
  Timer? _next;
  final AppState app;
  Database? _db;

  /// Players that are open now. The work waits for them.
  static int players = 0;

  static const _fine = {'number', 'poster', 'name', 'sound', 'people', 'language', 'famous', 'category'};

  /// Raised when the rules change: what was not found, or by a rule that changed, is looked at again.
  static const _rules = 4;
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

  static List<_Row> _read(Database db, String source) {
    db.execute('CREATE TABLE IF NOT EXISTS known(source TEXT, grp TEXT, tmdb INTEGER, how TEXT, name TEXT, year INTEGER, poster TEXT, others INTEGER, '
        'wrong INTEGER DEFAULT 0, at INTEGER, PRIMARY KEY(source, grp))');
    final has = {for (final r in db.select('PRAGMA table_info(known)')) r['name']};
    if (!has.contains('rules')) db.execute('ALTER TABLE known ADD COLUMN rules INTEGER DEFAULT 1');
    if (!has.contains('names')) db.execute("ALTER TABLE known ADD COLUMN names TEXT DEFAULT ''");
    return [
      for (final r in db.select('SELECT * FROM known WHERE source = ?', [source]))
        (
          key: r['grp'] as String, tmdb: r['tmdb'] as int?, how: r['how'] as String, name: r['name'] as String, year: r['year'] as int?, //
          poster: r['poster'] as String, others: r['others'] as int, wrong: r['wrong'] == 1, rules: r['rules'] as int, at: r['at'] as int,
          names: '${r['names'] ?? ''}'.split('\n').where((n) => n.isNotEmpty).toList(),
        ),
    ];
  }

  static String _nameKey(TitleKind k, String name, int year) => '${k.name}/${wordsOf(name).join(' ')}/$year';
  static Iterable<String> _nameKeys(String key, String name, List<String> names, int? year) sync* {
    if (year == null) return;
    final k = key.startsWith('movie') ? TitleKind.movie : TitleKind.series;
    for (final n in {name, ...names}) {
      if (n.isNotEmpty) yield _nameKey(k, n, year);
    }
  }

  /// All the names of a file of forty thousand, read and prepared away from the pictures.
  static (List<_Row>, Map<String, int>) _prepare(String path, String source) {
    final db = sqlite3.open(path);
    try {
      final rows = _read(db, source);
      return (rows, _namesOf(rows));
    } finally {
      db.dispose();
    }
  }

  static Future<(List<_Row>, Map<String, int>)> _prepareAway(String path, String source) => Isolate.run(() => _prepare(path, source));

  static Map<String, int> _namesOf(List<_Row> rows) {
    final out = <String, int>{};
    for (final r in rows) {
      if (r.tmdb == null || r.wrong) continue;
      for (final k in _nameKeys(r.key, r.name, r.names, r.year)) {
        // Two films of one name and year: the name says nothing.
        out[k] = out[k] == null || out[k] == r.tmdb ? r.tmdb! : -1;
      }
    }
    return out;
  }

  Future<void>? _opening;

  /// Reads what was found before. Safe to call again and again.
  Future<void> open() async {
    if (app.client == null) return;
    if (_source == app.source && _db != null) return _join();
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  Future<void> _open() async {
    if (running) stop();
    final source = app.source;
    List<_Row> rows;
    Map<String, int> names;
    if (_given) {
      rows = _read(_db!, source);
      names = _namesOf(rows);
    } else {
      final path = p.join(folder ?? (await Place.support()).path, 'identity.sqlite');
      (rows, names) = await _prepareAway(path, source);
      _db ??= sqlite3.open(path);
    }
    if (app.client == null || app.source != source) return;
    _source = source;
    _refused.clear();
    _rows
      ..clear()
      ..addEntries([for (final r in rows) MapEntry(r.key, r)]);
    _byName
      ..clear()
      ..addAll(names);
    _join();
  }

  /// Lays what is known beside the titles of now.
  void _join() {
    _all.clear();
    _byId.clear();
    final long = DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    for (final k in TitleKind.values) {
      for (final t in app.shelf(k).titles) {
        final r = _rows[t.key];
        if (r == null) continue;
        if (r.wrong) _refused[t.key] = r.tmdb;
        if (r.rules < _rules && (r.tmdb == null || r.wrong || (r.rules < 2 && _again.contains(r.how)))) continue;
        // TMDB grows: what it did not have a month ago is asked for again.
        if (r.tmdb == null && r.at < long) continue;
        _all[t.key] = Counted(t, _category(t), Known(r.tmdb, r.how, name: r.name, year: r.year, poster: r.poster, others: r.others, names: r.names), wrong: r.wrong);
        if (r.tmdb case final id? when !r.wrong) (_byId[id * 2 + k.index] ??= []).add(t.key);
      }
    }
    notifyListeners();
  }

  void _learn(Title t, Known k) {
    final id = k.tmdb;
    if (id == null) return;
    final list = _byId[id * 2 + t.kind.index] ??= [];
    if (!list.contains(t.key)) list.add(t.key);
    for (final n in _nameKeys(t.key, k.name, k.names, k.year)) {
      _byName[n] = _byName[n] == null || _byName[n] == id ? id : -1;
    }
  }

  // What pages ask

  /// The film a title of the subscription is. Null when it is not known.
  int? idOf(Title t) {
    final c = on ? _all[t.key] : null;
    return c == null || c.wrong ? null : c.known.tmdb;
  }

  /// All entries of the subscription that are this film, the likeliest first: a list may hold it under several names.
  List<Title> titlesOf(TitleKind kind, int id) {
    if (!on || _source.isEmpty || app.client == null || app.source != _source) return const [];
    final out = [for (final k in _byId[id * 2 + kind.index] ?? const <String>[]) if (app.byKey(k) case final t?) t];
    if (out.length < 2) return out;
    // "ج2" is a part of it, and a name of its own year says more.
    int rank(Title t) => (_part.hasMatch(t.rawName) ? 4 : 0) + (t.year == null ? 1 : 0);
    return out..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : app.versions(b).length - app.versions(a).length);
  }

  static final _part = RegExp(r'(?<=\s)(?:ج|الجزء)\s*[2-9٢-٩]|^\d{1,2}\s+[ء-ي]');

  /// The subscription's entry of a title that TMDB or a friend speaks of.
  Title? titleOf(Title t) {
    if (!on || _byId.isEmpty) return null;
    var id = t.tmdbId;
    if (id == null && t.year != null) {
      final found = {
        for (final n in {t.rawName, t.name})
          if (n.isNotEmpty)
            if (_byName[_nameKey(t.kind, n, t.year!)] case final i? when i > 0) i,
      };
      if (found.length == 1) id = found.first;
    }
    return id == null ? null : titlesOf(t.kind, id).firstOrNull;
  }

  // The work behind

  /// Starts by itself a while after the app opened, and again after the list was fetched anew.
  void begin({Duration after = const Duration(seconds: 45)}) {
    if (!here) return;
    _next?.cancel();
    _next = Timer(after, () async {
      try {
        await _askServer();
        if (on && app.client != null && app.tmdb != null && !app.refreshing) {
          await open();
          await start();
        }
      } catch (_) {
        // Tried again below.
      }
      begin(after: const Duration(hours: 3));
    });
  }

  Future<void> _askServer() async {
    final client = _http ?? http.Client();
    try {
      final r = await client.get(Uri.parse('${AccountClient.server}/rest/v1/app_flags?name=eq.identity&select=enabled'), headers: AccountClient.open).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) tell(r.body);
    } catch (_) {
      // The last answer holds.
    } finally {
      if (_http == null) client.close();
    }
  }

  /// Takes the server's word on whether this is used.
  @visibleForTesting
  void tell(String body) {
    final list = jsonDecode(body);
    final said = list is List && list.isNotEmpty && list.first is Map ? (list.first as Map)['enabled'] : null;
    if (said is! bool || said == on) return;
    _off = !said;
    app.store.setSetting('identity_off', said ? '0' : '1');
    if (!said && running) stop();
    app.changed();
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
    final mine = before.isAfter(now) ? before : now, next = mine.add(Duration(milliseconds: source ? (gentle ? 1500 : 450) : (gentle ? 120 : 55)));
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
    // The newest first; in no order when it is watched, so the part that is done tells of the whole.
    final left = [for (final k in TitleKind.values) for (final t in app.shelf(k).titles) if (!_all.containsKey(t.key)) t];
    gentle ? left.sort((a, b) => a.added.compareTo(b.added)) : left.shuffle();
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
    if (left.isEmpty && on) {
      app.letterboxd.apply();
      app.changed();
    }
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
        if (!wrong) _learn(t, k);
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

  void _keep(Title t, Known k, {bool wrong = false}) {
    final at = DateTime.now().millisecondsSinceEpoch;
    _rows[t.key] = (
      key: t.key, tmdb: k.tmdb, how: k.how, name: k.name, year: k.year, poster: k.poster, others: k.others, wrong: wrong, rules: _rules, at: at, names: k.names, //
    );
    _db?.execute('INSERT OR REPLACE INTO known (source, grp, tmdb, how, name, year, poster, others, wrong, at, rules, names) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
      [_source, t.key, k.tmdb, k.how, k.name, k.year, k.poster, k.others, wrong ? 1 : 0, at, _rules, k.names.join('\n')]);
  }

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
    if (c.known.tmdb case final id?) wrong ? _byId[id * 2 + c.title.kind.index]?.remove(c.title.key) : _learn(c.title, c.known);
    notifyListeners();
  }

  /// For a picture and for tests.
  @visibleForTesting
  void pose(List<Counted> list, {bool on = false}) {
    _source = app.source;
    _db ??= sqlite3.openInMemory();
    _all.addAll({for (final c in list) c.title.key: c});
    for (final c in list) {
      if (!c.wrong) _learn(c.title, c.known);
    }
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
    _next?.cancel();
    _db?.dispose();
    super.dispose();
  }
}
