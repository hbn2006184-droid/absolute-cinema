import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

/// On-device data. Holds no login.
class Store {
  Store(this._db) {
    if (_db.select('PRAGMA user_version').first.values.first != 2) {
      // Catalogue tables are only a cache, so an older layout is dropped and downloaded again.
      _db.execute('DROP TABLE IF EXISTS categories; DROP TABLE IF EXISTS channels; PRAGMA user_version = 2;');
    }
    _db.execute('''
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
''');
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

  List<String> myList(String source) => [
        for (final r in _db.select('SELECT grp FROM my_list WHERE source = ? ORDER BY at DESC', [source])) r['grp'] as String,
      ];

  void setInMyList(String source, String key, bool on) => on
      ? _db.execute('INSERT OR REPLACE INTO my_list VALUES(?,?,?)', [source, key, _now])
      : _db.execute('DELETE FROM my_list WHERE source = ? AND grp = ?', [source, key]);

  void saveProgress(String source, Progress p) => _db.execute('INSERT OR REPLACE INTO progress VALUES(?,?,?,?,?,?,?,?,?,?,?)',
      [source, p.kind.name, p.itemId, p.titleKey, p.titleId, p.season, p.episode, p.position, p.duration, p.done ? 1 : 0, p.at]);

  void clearProgress(String source, String key) =>
      _db.execute('DELETE FROM progress WHERE source = ? AND grp = ?', [source, key]);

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
