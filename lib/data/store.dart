import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

/// On-device data. Holds no login.
class Store {
  Store(this._db) {
    _db.execute('''
PRAGMA journal_mode = WAL;
CREATE TABLE IF NOT EXISTS categories(source TEXT, id TEXT, name TEXT, ord INTEGER, PRIMARY KEY(source, id));
CREATE TABLE IF NOT EXISTS channels(source TEXT, id TEXT, name TEXT, category TEXT, logo TEXT, ord INTEGER, PRIMARY KEY(source, id));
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

  void saveCatalogue(String source, List<Category> cats, List<Channel> channels) {
    _db.execute('BEGIN');
    try {
      _db.execute('DELETE FROM categories WHERE source = ?', [source]);
      _db.execute('DELETE FROM channels WHERE source = ?', [source]);
      final c = _db.prepare('INSERT OR REPLACE INTO categories VALUES(?,?,?,?)');
      for (final (i, x) in cats.indexed) {
        c.execute([source, x.id, x.name, i]);
      }
      c.dispose();
      final s = _db.prepare('INSERT OR REPLACE INTO channels VALUES(?,?,?,?,?,?)');
      for (final (i, x) in channels.indexed) {
        s.execute([source, x.id, x.name, x.categoryId, x.logo, i]);
      }
      s.dispose();
      setSetting('fetched:$source', '${DateTime.now().millisecondsSinceEpoch}');
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  List<Category> categories(String source) => [
        for (final r in _db.select('SELECT id, name FROM categories WHERE source = ? ORDER BY ord', [source]))
          Category(r['id'] as String, r['name'] as String),
      ];

  List<Channel> channels(String source) => [
        for (final r
            in _db.select('SELECT id, name, category, logo FROM channels WHERE source = ? ORDER BY ord', [source]))
          Channel(
              id: r['id'] as String,
              name: r['name'] as String,
              categoryId: r['category'] as String,
              logo: r['logo'] as String),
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
