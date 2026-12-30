import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'letterboxd_client.dart' show LoggedFilm, Member;
import 'models.dart';

part 'store_sync.dart';

/// On-device data. Holds no login.
class Store {
  Store(this._db) {
    if (_db.select('PRAGMA user_version').first.values.first != 2) {
      // Catalogue tables are only a cache, so an older layout is dropped and downloaded again.
      _db.execute('DROP TABLE IF EXISTS categories; DROP TABLE IF EXISTS channels; PRAGMA user_version = 2;');
    }
    final hadSeen = _db.select("SELECT 1 FROM sqlite_master WHERE name = 'seen'").isNotEmpty;
    _db.execute('''
PRAGMA busy_timeout = 5000;
PRAGMA journal_mode = WAL;
CREATE TABLE IF NOT EXISTS categories(source TEXT, kind TEXT, id TEXT, name TEXT, ord INTEGER, PRIMARY KEY(source, kind, id));
CREATE TABLE IF NOT EXISTS channels(source TEXT, id TEXT, name TEXT, category TEXT, logo TEXT, added INTEGER, ord INTEGER, PRIMARY KEY(source, id));
CREATE TABLE IF NOT EXISTS titles(source TEXT, kind TEXT, id TEXT, grp TEXT, name TEXT, raw TEXT, poster TEXT, rating REAL,
  year INTEGER, category TEXT, added INTEGER, genre TEXT, tmdb INTEGER, ext TEXT, ord INTEGER, PRIMARY KEY(source, kind, id));
CREATE TABLE IF NOT EXISTS my_list(source TEXT, grp TEXT, at INTEGER, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS progress(source TEXT, kind TEXT, item TEXT, grp TEXT, title TEXT, season INTEGER, episode INTEGER,
  pos INTEGER, dur INTEGER, done INTEGER, at INTEGER, PRIMARY KEY(source, kind, item));
CREATE TABLE IF NOT EXISTS web_cache(k TEXT PRIMARY KEY, v TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS favorites(source TEXT, grp TEXT, at INTEGER, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS recents(source TEXT, grp TEXT, at INTEGER, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS preferred_quality(source TEXT, grp TEXT, channel TEXT, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS health(source TEXT, channel TEXT, fails INTEGER, PRIMARY KEY(source, channel));
CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS seen(source TEXT, grp TEXT, season INTEGER, episode INTEGER, at INTEGER, PRIMARY KEY(source, grp, season, episode));
CREATE TABLE IF NOT EXISTS episode_counts(source TEXT, grp TEXT, n INTEGER, at INTEGER, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS matches(source TEXT, grp TEXT, tmdb INTEGER, PRIMARY KEY(source, grp));
CREATE TABLE IF NOT EXISTS imdb_numbers(grp TEXT PRIMARY KEY, n INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS openings(grp TEXT, season INTEGER, episode INTEGER, print BLOB, at INTEGER, PRIMARY KEY(grp, season, episode));
CREATE TABLE IF NOT EXISTS follows(id INTEGER PRIMARY KEY, name TEXT, photo TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS watch_log(source TEXT, day TEXT, kind TEXT, genre TEXT, secs INTEGER, PRIMARY KEY(source, day, kind, genre));
CREATE TABLE IF NOT EXISTS lb_members(name TEXT PRIMARY KEY, shown TEXT, me INTEGER, at INTEGER);
CREATE TABLE IF NOT EXISTS lb_films(member TEXT, film TEXT, wanted INTEGER, name TEXT, year INTEGER, tmdb INTEGER, rating REAL,
  at INTEGER, poster TEXT, link TEXT, PRIMARY KEY(member, film, wanted));
CREATE TABLE IF NOT EXISTS lb_tried(film TEXT PRIMARY KEY, at INTEGER);
CREATE TABLE IF NOT EXISTS lb_applied(source TEXT, film TEXT, wanted INTEGER, PRIMARY KEY(source, film, wanted));
CREATE TABLE IF NOT EXISTS delays(source TEXT, grp TEXT, subs REAL, audio REAL, PRIMARY KEY(source, grp));
''');
    if (!hadSeen) {
      // Earlier versions kept "finished" only beside the stopping place.
      _db.execute('INSERT OR IGNORE INTO seen SELECT source, grp, season, episode, at FROM progress WHERE done = 1');
    }
    _trackChanges();
  }
  factory Store.open(String path) => Store(sqlite3.open(path));
  factory Store.memory() => Store(sqlite3.openInMemory());
  final Database _db;

  /// A channel is treated as dead after this many failed viewings in a row.
  static const deadAfter = 3;

  void _replace(String source, String table, String kindColumn, String kind, List<List<Object?>> rows, int columns) {
    _db.execute('DELETE FROM $table WHERE source = ?${kindColumn.isEmpty ? '' : ' AND $kindColumn = ?'}',
        [source, if (kindColumn.isNotEmpty) kind]);
    final st = _db.prepare('INSERT OR REPLACE INTO $table VALUES(${List.filled(columns, '?').join(',')})');
    for (final r in rows) {
      st.execute(r);
    }
    st.dispose();
  }

  void _transaction(void Function() work) {
    _db.execute('BEGIN');
    try {
      work();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _saveCategories(String source, String kind, List<Category> cats) => _replace(source, 'categories', 'kind', kind,
      [for (final (i, x) in cats.indexed) [source, kind, x.id, x.name, i]], 5);

  void saveCatalogue(String source, List<Category> cats, List<Channel> channels) => _transaction(() {
        _saveCategories(source, 'live', cats);
        _replace(source, 'channels', '', '',
            [for (final (i, x) in channels.indexed) [source, x.id, x.name, x.categoryId, x.logo, x.added, i]], 7);
        setSetting('fetched:$source', '${DateTime.now().millisecondsSinceEpoch}');
      });

  void saveTitles(String source, TitleKind kind, List<Category> cats, List<Title> titles) => _transaction(() {
        _saveCategories(source, kind.name, cats);
        _replace(source, 'titles', 'kind', kind.name, [
          for (final (i, t) in titles.indexed)
            [source, kind.name, t.id, t.key, t.name, t.rawName, t.poster, t.rating, t.year, t.categoryId, t.added,
              t.genre, t.tmdbId, t.ext, i],
        ], 15);
      });

  List<Title> titles(String source, TitleKind kind) => [
        for (final r in _db.select('SELECT * FROM titles WHERE source = ? AND kind = ? ORDER BY ord', [source, kind.name]))
          Title(
            kind: kind, id: r['id'] as String, key: r['grp'] as String, name: r['name'] as String,
            rawName: r['raw'] as String, poster: r['poster'] as String, rating: (r['rating'] as num).toDouble(),
            year: r['year'] as int?, categoryId: r['category'] as String, added: r['added'] as int,
            genre: r['genre'] as String, tmdbId: r['tmdb'] as int?, ext: r['ext'] as String,
          ),
      ];

  /// IMDb's number of each title it is known for; 0 where there was none, which is asked again after a month.
  Map<String, int> imdbNumbers() => {
        for (final r in _db.select('SELECT grp, n FROM imdb_numbers WHERE n > 0 OR at > ?', [_now - const Duration(days: 30).inMicroseconds]))
          r['grp'] as String: r['n'] as int,
      };
  void setImdbNumber(String key, int n) => _db.execute('INSERT OR REPLACE INTO imdb_numbers VALUES(?,?,?)', [key, n, _now]);
  void forgetImdbNumber(String key) => _db.execute('DELETE FROM imdb_numbers WHERE grp = ?', [key]);

  /// How the last episodes of a season begin, and under 0 its opening once that is known. Sounds can't be made from them again.
  Map<int, Uint8List> openings(String key, int season, int besides) => {
        for (final r in _db.select(
            'SELECT episode, print FROM openings WHERE grp = ? AND season = ? AND (episode = 0 OR episode != ?) ORDER BY episode = 0 DESC, at DESC LIMIT 3',
            [key, season, besides]))
          r['episode'] as int: r['print'] as Uint8List,
      };
  void keepOpening(String key, int season, int episode, Uint8List print) {
    _db
      ..execute('INSERT OR REPLACE INTO openings VALUES(?,?,?,?,?)', [key, season, episode, print, _now])
      ..execute('DELETE FROM openings WHERE grp = ? AND season = ? AND episode NOT IN '
          '(SELECT episode FROM openings WHERE grp = ? AND season = ? ORDER BY episode = 0 DESC, at DESC LIMIT 4)', [key, season, key, season])
      ..execute('DELETE FROM openings WHERE at < (SELECT at FROM openings ORDER BY at DESC LIMIT 1 OFFSET 120)');
  }

  List<String> myList(String source) => [
        for (final r in _db.select('SELECT grp FROM my_list WHERE source = ? ORDER BY at DESC', [source])) r['grp'] as String,
      ];

  void setInMyList(String source, String key, bool on) => on
      ? _db.execute('INSERT OR REPLACE INTO my_list VALUES(?,?,?)', [source, key, _now])
      : _db.execute('DELETE FROM my_list WHERE source = ? AND grp = ?', [source, key]);

  void saveProgress(String source, Progress p) {
    // The place carried over from another provider has done its work.
    _db.execute("DELETE FROM progress WHERE source = ? AND grp = ? AND season = ? AND episode = ? AND item LIKE 'moved:%'",
        [source, p.titleKey, p.season, p.episode]);
    _db.execute('INSERT OR REPLACE INTO progress VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [source, p.kind.name, p.itemId, p.titleKey, p.titleId, p.season, p.episode, p.position, p.duration, p.done ? 1 : 0, p.at]);
  }

  /// Gives everything kept under one source to another, when the viewer changes the details of a subscription.
  /// The old marks stay too: another device may still use the old details, and would lose them otherwise.
  /// With [same] the provider is the same one, so its own numbers still hold.
  void carryOver(String from, String to, {required bool same}) => _transaction(() {
        void copy(String table, List<String> keys, List<String> rest, {String? newer, Map<String, String> as = const {}}) {
          final all = [...keys, ...rest];
          final update = newer == null
              ? 'DO NOTHING'
              : 'DO UPDATE SET ${rest.map((c) => '$c = excluded.$c').join(', ')} WHERE excluded.$newer > $table.$newer';
          _db.execute(
              'INSERT INTO $table(source, ${all.join(', ')}) SELECT ?, ${all.map((c) => as[c] ?? c).join(', ')} '
              'FROM $table WHERE source = ? ON CONFLICT(source, ${keys.join(', ')}) $update',
              [to, from]);
        }

        // Known by name, so they hold anywhere.
        for (final t in const ['favorites', 'recents', 'my_list']) {
          copy(t, ['grp'], ['at'], newer: 'at');
        }
        copy('seen', ['grp', 'season', 'episode'], ['at'], newer: 'at');
        copy('matches', ['grp'], ['tmdb']);
        copy('delays', ['grp'], ['subs', 'audio']);
        copy('lb_applied', ['film', 'wanted'], []);
        copy('watch_log', ['day', 'kind', 'genre'], ['secs']);
        copy('progress', ['kind', 'item'], ['grp', 'title', 'season', 'episode', 'pos', 'dur', 'done', 'at'], newer: 'at',
            // Another provider's numbers would point at the wrong film; the name still finds the right one.
            as: same ? const {} : const {'item': "CASE WHEN item LIKE 'moved:%' THEN item ELSE 'moved:' || item END", 'title': "''"});
        if (!same) return;
        copy('preferred_quality', ['grp'], ['channel']);
        copy('episode_counts', ['grp'], ['n', 'at'], newer: 'at');
        for (final t in const ['health', 'categories', 'channels', 'titles']) {
          _db.execute('DELETE FROM $t WHERE source = ?', [to]);
          _db.execute('UPDATE $t SET source = ? WHERE source = ?', [to, from]);
        }
        _db.execute('INSERT OR REPLACE INTO settings SELECT replace(k, ?, ?), v FROM settings WHERE instr(k, ?) > 0', [from, to, from]);
      });

  void clearProgress(String source, String key) =>
      _db.execute('DELETE FROM progress WHERE source = ? AND grp = ?', [source, key]);

  void clearAllProgress(String source) => _transaction(() {
        _db.execute('DELETE FROM progress WHERE source = ?', [source]);
        _db.execute('DELETE FROM seen WHERE source = ?', [source]);
      });

  // Finished movies and episodes. A movie is season 0, episode 0; so is a series marked as a whole.

  Map<String, Map<(int, int), int>> seen(String source) {
    final out = <String, Map<(int, int), int>>{};
    for (final r in _db.select('SELECT grp, season, episode, at FROM seen WHERE source = ?', [source])) {
      (out[r['grp'] as String] ??= {})[(r['season'] as int, r['episode'] as int)] = r['at'] as int;
    }
    return out;
  }

  void setSeen(String source, String key, Iterable<(int, int)> items, bool on) => _transaction(() {
        for (final (s, e) in items) {
          if (on) {
            _db.execute('INSERT OR IGNORE INTO seen VALUES(?,?,?,?,?)', [source, key, s, e, _now]);
          } else {
            _db.execute('DELETE FROM seen WHERE source = ? AND grp = ? AND season = ? AND episode = ?', [source, key, s, e]);
          }
          // Either way the old stopping place no longer means anything.
          _db.execute('DELETE FROM progress WHERE source = ? AND grp = ? AND season = ? AND episode = ?', [source, key, s, e]);
        }
      });

  void addSeen(String source, String key, int season, int episode, {DateTime? at}) => _db.execute(
      'INSERT OR REPLACE INTO seen VALUES(?,?,?,?,?)', [source, key, season, episode, at?.microsecondsSinceEpoch ?? _now]);

  // Letterboxd

  List<Member> members() => [
        for (final r in _db.select('SELECT * FROM lb_members ORDER BY me DESC, at'))
          Member(r['name'] as String, r['shown'] as String, me: r['me'] == 1),
      ];

  void saveMember(String name, String shown, {required bool me}) => _db.execute(
      'INSERT INTO lb_members VALUES(?,?,?,?) ON CONFLICT(name) DO UPDATE SET shown = excluded.shown',
      [name, shown, me ? 1 : 0, _now]);

  void removeMember(String name) => _transaction(() {
        _db.execute('DELETE FROM lb_members WHERE name = ?', [name]);
        _db.execute('DELETE FROM lb_films WHERE member = ?', [name]);
      });

  /// The feed knows more than the export file, so neither wipes what the other left.
  void logFilms(String member, List<LoggedFilm> films) => _transaction(() {
        final st = _db.prepare('''
INSERT INTO lb_films VALUES(?,?,?,?,?,?,?,?,?,?) ON CONFLICT(member, film, wanted) DO UPDATE SET
  tmdb = COALESCE(excluded.tmdb, tmdb), rating = COALESCE(excluded.rating, rating),
  at = MAX(COALESCE(excluded.at, 0), COALESCE(at, 0)),
  poster = CASE excluded.poster WHEN '' THEN poster ELSE excluded.poster END,
  link = CASE excluded.link WHEN '' THEN link ELSE excluded.link END''');
        // Oldest first, so the latest rating of a film seen twice is the one that stays.
        for (final f in films.reversed) {
          st.execute([member, f.key, f.wanted ? 1 : 0, f.name, f.year, f.tmdbId, f.rating,
            f.at?.microsecondsSinceEpoch, f.poster, f.link]);
        }
        st.dispose();
      });

  /// Films whose number was looked for, found or not. One not found is tried again after a month.
  bool triedFilm(String film) {
    final r = _db.select('SELECT at FROM lb_tried WHERE film = ?', [film]).firstOrNull;
    return r != null && _now - (r['at'] as int) < const Duration(days: 30).inMicroseconds;
  }

  void numberFilm(String film, int? tmdb, String poster) {
    _db.execute('INSERT OR REPLACE INTO lb_tried VALUES(?,?)', [film, _now]);
    if (tmdb == null) return;
    _db.execute("UPDATE lb_films SET tmdb = ?, poster = CASE poster WHEN '' THEN ? ELSE poster END WHERE film = ? AND tmdb IS NULL", [tmdb, poster, film]);
  }

  List<LoggedFilm> loggedFilms(String member) => [
        for (final r in _db.select('SELECT * FROM lb_films WHERE member = ? ORDER BY at DESC', [member]))
          LoggedFilm(
              name: r['name'] as String,
              year: r['year'] as int?,
              tmdbId: r['tmdb'] as int?,
              rating: (r['rating'] as num?)?.toDouble(),
              at: switch (r['at'] as int?) { null || 0 => null, final v => DateTime.fromMicrosecondsSinceEpoch(v) },
              poster: r['poster'] as String,
              link: r['link'] as String,
              wanted: r['wanted'] == 1),
      ];

  Set<(String, bool)> appliedFilms(String source) => {
        for (final r in _db.select('SELECT film, wanted FROM lb_applied WHERE source = ?', [source]))
          (r['film'] as String, r['wanted'] == 1),
      };

  void markApplied(String source, List<(String, bool)> films) => _transaction(() {
        for (final (film, wanted) in films) {
          _db.execute('INSERT OR IGNORE INTO lb_applied VALUES(?,?,?)', [source, film, wanted ? 1 : 0]);
        }
      });

  void dropProgress(String source, Progress p) =>
      _db.execute('DELETE FROM progress WHERE source = ? AND kind = ? AND item = ?', [source, p.kind.name, p.itemId]);

  /// How many episodes a series had, and when that was counted.
  Map<String, (int, int)> episodeCounts(String source) => {
        for (final r in _db.select('SELECT grp, n, at FROM episode_counts WHERE source = ?', [source]))
          r['grp'] as String: (r['n'] as int, r['at'] as int),
      };
  void setEpisodeCount(String source, String key, int n) =>
      _db.execute('INSERT OR REPLACE INTO episode_counts VALUES(?,?,?,?)', [source, key, n, _now]);

  // News about series. Kept as settings, and only on this device.

  /// How long after the last viewing a series still counts as being watched.
  static const _following = Duration(days: 180);

  /// Series the viewer wants to hear about: the ones being watched, with what the bell added and took away.
  List<Title> ringing(String source, {int most = 40}) {
    final since = DateTime.now().subtract(_following).microsecondsSinceEpoch;
    final keys = [
      for (final r in _db.select('''
SELECT grp, max(at) AS last FROM (
  SELECT grp, at FROM seen WHERE source = ?1 UNION ALL SELECT grp, at FROM progress WHERE source = ?1
  UNION ALL SELECT substr(k, length(?2) + 1), ?4 FROM settings WHERE substr(k, 1, length(?2)) = ?2 AND v = '1')
WHERE grp LIKE 'series/%' AND at >= ?3 AND NOT EXISTS (SELECT 1 FROM settings WHERE k = ?2 || grp AND v = '0')
GROUP BY grp ORDER BY last DESC LIMIT ?5''', [source, 'bell:$source:', since, _now, most]))
        r['grp'] as String,
    ];
    return [for (final k in keys) if (_series(source, k) case final t?) t];
  }

  /// The copy of a series the viewer watches, or the first one.
  Title? _series(String source, String key) {
    final r = _db.select('''
SELECT id, name, raw, poster FROM titles WHERE source = ?1 AND kind = 'series' AND grp = ?2
ORDER BY id = (SELECT title FROM progress WHERE source = ?1 AND grp = ?2 ORDER BY at DESC LIMIT 1) DESC, ord LIMIT 1''', [source, key]);
    if (r.isEmpty) return null;
    final t = r.first;
    return Title(
        kind: TitleKind.series, id: t['id'] as String, key: key, name: t['name'] as String,
        rawName: t['raw'] as String, poster: t['poster'] as String);
  }

  bool rings(String source, String key) => switch (setting('bell:$source:$key')) {
        final v? => v == '1',
        null => _db.select(
            'SELECT 1 FROM (SELECT at FROM seen WHERE source = ?1 AND grp = ?2 UNION ALL SELECT at FROM progress WHERE source = ?1 AND grp = ?2) '
            'WHERE at >= ?3 LIMIT 1',
            [source, key, DateTime.now().subtract(_following).microsecondsSinceEpoch]).isNotEmpty,
      };
  void setBell(String source, String key, bool on) => setSetting('bell:$source:$key', on ? '1' : '0');

  /// The last episode the viewer was told of, as "season.episode".
  String? heard(String source, String key) => setting('heard:$source:$key');
  void setHeard(String source, String key, String last) => setSetting('heard:$source:$key', last);
  bool hasSeen(String source, String key, int season, int episode) => _db.select(
      'SELECT 1 FROM seen WHERE source = ? AND grp = ? AND season = ? AND episode = ?', [source, key, season, episode]).isNotEmpty;

  int? match(String source, String key) {
    final r = _db.select('SELECT tmdb FROM matches WHERE source = ? AND grp = ?', [source, key]);
    return r.isEmpty ? null : r.first['tmdb'] as int;
  }

  void setMatch(String source, String key, int tmdb) =>
      _db.execute('INSERT OR REPLACE INTO matches VALUES(?,?,?)', [source, key, tmdb]);

  List<(Person, int)> follows() => [
        for (final r in _db.select('SELECT * FROM follows ORDER BY at DESC'))
          (Person(r['name'] as String, photo: r['photo'] as String, id: r['id'] as int), r['at'] as int),
      ];
  void setFollow(Person p, bool on) => on
      ? _db.execute('INSERT OR REPLACE INTO follows VALUES(?,?,?,?)', [p.id, p.name, p.photo, _now])
      : _db.execute('DELETE FROM follows WHERE id = ?', [p.id]);

  /// Subtitle and sound delay in seconds.
  (double, double) delays(String source, String key) {
    final r = _db.select('SELECT subs, audio FROM delays WHERE source = ? AND grp = ?', [source, key]);
    return r.isEmpty ? (0, 0) : ((r.first['subs'] as num).toDouble(), (r.first['audio'] as num).toDouble());
  }

  void setDelays(String source, String key, double subs, double audio) =>
      _db.execute('INSERT OR REPLACE INTO delays VALUES(?,?,?,?)', [source, key, subs, audio]);

  // Watching time, added up per day.

  static String dayOf(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  void logWatching(String source, String kind, String genre, int seconds, [DateTime? when]) => _db.execute(
      'INSERT INTO watch_log VALUES(?,?,?,?,?) ON CONFLICT(source, day, kind, genre) DO UPDATE SET secs = secs + excluded.secs',
      [source, dayOf(when ?? DateTime.now()), kind, genre, seconds]);

  Map<String, int> secondsPerDay(String source, String from) => {
        for (final r in _db.select(
            'SELECT day, SUM(secs) s FROM watch_log WHERE source = ? AND day >= ? GROUP BY day', [source, from]))
          r['day'] as String: r['s'] as int,
      };
  Map<String, int> secondsPerGenre(String source, String from) => {
        for (final r in _db.select(
            "SELECT genre, SUM(secs) s FROM watch_log WHERE source = ? AND day >= ? AND genre <> '' GROUP BY genre ORDER BY s DESC",
            [source, from]))
          r['genre'] as String: r['s'] as int,
      };

  void clearPictures() => _db.execute('DELETE FROM web_cache');

  /// Newest first.
  List<Progress> progress(String source) => [
        for (final r in _db.select('SELECT * FROM progress WHERE source = ? ORDER BY at DESC', [source]))
          Progress(
            kind: TitleKind.values.byName(r['kind'] as String), itemId: r['item'] as String, titleKey: r['grp'] as String,
            titleId: r['title'] as String, season: r['season'] as int, episode: r['episode'] as int,
            position: r['pos'] as int, duration: r['dur'] as int, done: r['done'] == 1, at: r['at'] as int,
          ),
      ];

  String? cached(String key, Duration maxAge) {
    final r = _db.select('SELECT v FROM web_cache WHERE k = ? AND at > ?', [key, _now - maxAge.inMicroseconds]);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  void cache(String key, String value) {
    _db.execute('INSERT OR REPLACE INTO web_cache VALUES(?,?,?)', [key, value, _now]);
    _db.execute('DELETE FROM web_cache WHERE at < ?', [_now - const Duration(days: 60).inMicroseconds]);
  }

  List<Category> categories(String source, [String kind = 'live']) => [
        for (final r
            in _db.select('SELECT id, name FROM categories WHERE source = ? AND kind = ? ORDER BY ord', [source, kind]))
          Category(r['id'] as String, r['name'] as String),
      ];

  List<Channel> channels(String source) => [
        for (final r
            in _db.select('SELECT id, name, category, logo, added FROM channels WHERE source = ? ORDER BY ord', [source]))
          Channel(
              id: r['id'] as String,
              name: r['name'] as String,
              categoryId: r['category'] as String,
              logo: r['logo'] as String,
              added: r['added'] as int),
      ];

  DateTime? fetchedAt(String source) {
    final ms = int.tryParse(setting('fetched:$source') ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Set<String> favorites(String source) => {
        for (final r in _db.select('SELECT grp FROM favorites WHERE source = ? ORDER BY at', [source]))
          r['grp'] as String,
      };

  void setFavorite(String source, String group, bool on) => on
      ? _db.execute('INSERT OR REPLACE INTO favorites VALUES(?,?,?)', [source, group, _now])
      : _db.execute('DELETE FROM favorites WHERE source = ? AND grp = ?', [source, group]);

  List<String> recents(String source) => [
        for (final r in _db.select('SELECT grp FROM recents WHERE source = ? ORDER BY at DESC LIMIT 40', [source]))
          r['grp'] as String,
      ];

  void addRecent(String source, String group) =>
      _db.execute('INSERT OR REPLACE INTO recents VALUES(?,?,?)', [source, group, _now]);

  /// The fixed quality chosen for a channel, or null for automatic.
  String? preferred(String source, String group) {
    final r = _db.select('SELECT channel FROM preferred_quality WHERE source = ? AND grp = ?', [source, group]);
    return r.isEmpty ? null : r.first['channel'] as String;
  }

  void setPreferred(String source, String group, String? channel) => channel == null
      ? _db.execute('DELETE FROM preferred_quality WHERE source = ? AND grp = ?', [source, group])
      : _db.execute('INSERT OR REPLACE INTO preferred_quality VALUES(?,?,?)', [source, group, channel]);

  Set<String> dead(String source) => {
        for (final r in _db.select('SELECT channel FROM health WHERE source = ? AND fails >= ?', [source, deadAfter]))
          r['channel'] as String,
      };

  void reportFailure(String source, String channel) => _db.execute(
      'INSERT INTO health VALUES(?,?,1) ON CONFLICT(source, channel) DO UPDATE SET fails = fails + 1',
      [source, channel]);

  void reportWorking(String source, String channel) =>
      _db.execute('DELETE FROM health WHERE source = ? AND channel = ?', [source, channel]);

  String? setting(String key) {
    final r = _db.select('SELECT v FROM settings WHERE k = ?', [key]);
    return r.isEmpty ? null : r.first['v'] as String;
  }

  void setSetting(String key, String value) =>
      _db.execute('INSERT OR REPLACE INTO settings VALUES(?,?)', [key, value]);

  int get _now => DateTime.now().microsecondsSinceEpoch;
  void close() => _db.dispose();
}
