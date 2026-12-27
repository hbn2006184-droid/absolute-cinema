part of 'store.dart';

/// One kind of mark that follows the viewer between devices, and the table that holds it.
class _Tracked {
  const _Tracked(this.kind, this.table, this.item, this.keys, this.columns,
      {this.source = '@source', this.at = '1', this.when = '1'});
  final String kind, table;

  /// SQL for the item's name inside the kind; @ stands for the row.
  final String item;

  /// The columns the name is made of, in order.
  final List<String> keys;
  final List<String> columns;
  final String source, at, when;
  bool get shared => source != '@source';
}

/// Settings that suit one screen only and stay where they were chosen.
const _screenOnly = ['posterSize', 'fit', 'subSize', 'intro', 'startPage'];

final _tracked = [
  const _Tracked('fav', 'favorites', '@grp', ['grp'], ['at'], at: '@at / 1000'),
  const _Tracked('recent', 'recents', '@grp', ['grp'], ['at'], at: '@at / 1000'),
  const _Tracked('list', 'my_list', '@grp', ['grp'], ['at'], at: '@at / 1000'),
  const _Tracked('seen', 'seen', "@grp || '|' || @season || '|' || @episode", ['grp', 'season', 'episode'], ['at'],
      at: '@at / 1000'),
  const _Tracked('progress', 'progress', "@kind || '|' || @item", ['kind', 'item'],
      ['grp', 'title', 'season', 'episode', 'pos', 'dur', 'done', 'at'],
      at: '@at / 1000'),
  const _Tracked('match', 'matches', '@grp', ['grp'], ['tmdb']),
  const _Tracked('quality', 'preferred_quality', '@grp', ['grp'], ['channel']),
  const _Tracked('lb_done', 'lb_applied', "@film || '|' || @wanted", ['film', 'wanted'], []),
  const _Tracked('follow', 'follows', '@id', ['id'], ['name', 'photo', 'at'], source: "'all'", at: '@at / 1000'),
  const _Tracked('lb', 'lb_members', '@name', ['name'], ['shown', 'me', 'at'], source: "'all'", at: '@at / 1000'),
  _Tracked('setting', 'settings', '@k', const ['k'], const ['v'],
      source: "'all'",
      when: "(@k IN ('row_order', 'row_hidden', 'profile_name', 'profile_avatar') OR @k LIKE 'cats\\_%' ESCAPE '\\' OR (@k LIKE 'pref:%' AND "
          "@k NOT IN (${_screenOnly.map((k) => "'pref:$k'").join(', ')})))"),
];

/// One mark on its way to or from the account.
class SyncItem {
  const SyncItem(
      {required this.source, required this.kind, required this.item, required this.at, this.deleted = false, this.data = const {}});
  factory SyncItem.fromJson(Map<String, dynamic> j) => SyncItem(
      source: j['source_key'] as String,
      kind: j['kind'] as String,
      item: j['item'] as String,
      at: (j['at'] as num).toInt(),
      deleted: j['deleted'] == true,
      data: (j['data'] as Map<String, dynamic>?) ?? const {});
  final String source, kind, item;

  /// When it was last changed, in milliseconds.
  final int at;
  final bool deleted;
  final Map<String, dynamic> data;

  Map<String, dynamic> toJson() =>
      {'source_key': source, 'kind': kind, 'item': item, 'at': at, 'deleted': deleted, 'data': data};
}

/// Remembers what changed on this device and takes in what changed on the others.
/// The database notes every change itself, so no page has to think of it.
extension StoreSync on Store {
  static const _now = "CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)";

  void _trackChanges() {
    _db.execute('''
CREATE TABLE IF NOT EXISTS sync_meta(source TEXT, kind TEXT, item TEXT, at INTEGER, deleted INTEGER, dirty INTEGER,
  PRIMARY KEY(source, kind, item));
CREATE INDEX IF NOT EXISTS sync_waiting ON sync_meta(kind) WHERE dirty = 1;
CREATE TABLE IF NOT EXISTS sync_state(k TEXT PRIMARY KEY, v TEXT);
''');
    for (final t in _tracked) {
      for (final event in const ['INSERT', 'UPDATE', 'DELETE']) {
        final row = event == 'DELETE' ? 'OLD.' : 'NEW.';
        String on(String sql) => sql.replaceAll('@', row);
        final key = 'source = ${on(t.source)} AND kind = \'${t.kind}\' AND item = ${on(t.item)}';
        final gone = event == 'DELETE' ? 1 : 0;
        final same = event == 'UPDATE' && t.columns.isNotEmpty
            ? ' AND (${t.columns.map((c) => 'OLD.$c IS NOT NEW.$c').join(' OR ')})'
            : '';
        // Two plain steps: an outer INSERT OR REPLACE would override a conflict rule written in here.
        _db.execute('''
DROP TRIGGER IF EXISTS sync_${t.kind}_$event;
CREATE TRIGGER sync_${t.kind}_$event AFTER $event ON ${t.table}
WHEN ${on(t.when)}$same AND NOT EXISTS (SELECT 1 FROM sync_state WHERE k = 'applying') BEGIN
  UPDATE sync_meta SET at = MAX($_now, at + 1), deleted = $gone, dirty = 1 WHERE $key;
  INSERT INTO sync_meta SELECT ${on(t.source)}, '${t.kind}', ${on(t.item)}, $_now, $gone, 1
    WHERE NOT EXISTS (SELECT 1 FROM sync_meta WHERE $key);
END;''');
      }
    }
    if (_state('seeded') == null) {
      _seed();
      _setState('seeded', '1');
    }
  }

  /// Notes everything already on the device. Things with no known time count as the oldest.
  void _seed() {
    for (final t in _tracked) {
      String on(String sql) => sql.replaceAll('@', 't.');
      _db.execute('INSERT OR IGNORE INTO sync_meta SELECT ${on(t.source)}, \'${t.kind}\', ${on(t.item)}, ${on(t.at)}, 0, 1 '
          'FROM ${t.table} t WHERE ${on(t.when)}');
    }
  }

  String? _state(String k) {
    final r = _db.select('SELECT v FROM sync_state WHERE k = ?', [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  void _setState(String k, String? v) => v == null
      ? _db.execute('DELETE FROM sync_state WHERE k = ?', [k])
      : _db.execute('INSERT OR REPLACE INTO sync_state VALUES(?,?)', [k, v]);

  /// The account whose marks this device holds.
  String? get syncUser => _state('user');
  set syncUser(String? id) => _setState('user', id);

  /// How far this device has read the account's changes.
  int get syncCursor => int.tryParse(_state('cursor') ?? '') ?? 0;
  set syncCursor(int v) => _setState('cursor', '$v');

  bool get hasUnsent => _db.select('SELECT 1 FROM sync_meta WHERE dirty = 1 LIMIT 1').isNotEmpty;

  /// Changes waiting to go to the account, at most [most].
  List<SyncItem> unsent([int most = 400]) {
    final out = <SyncItem>[
      for (final r in _db.select(
          'SELECT source, kind, item, at FROM sync_meta WHERE dirty = 1 AND deleted = 1 LIMIT ?', [most]))
        SyncItem(
            source: r['source'] as String,
            kind: r['kind'] as String,
            item: r['item'] as String,
            at: r['at'] as int,
            deleted: true),
    ];
    for (final t in _tracked) {
      if (out.length >= most) break;
      String on(String sql) => sql.replaceAll('@', 't.');
      final rows = _db.select(
          'SELECT m.source m0, m.item m1, m.at m2${t.columns.map((c) => ', t.$c c_$c').join()} FROM ${t.table} t '
          'CROSS JOIN sync_meta m ON m.source = ${on(t.source)} AND m.kind = \'${t.kind}\' AND m.item = ${on(t.item)} '
          'WHERE m.dirty = 1 AND m.deleted = 0 LIMIT ?',
          [most - out.length]);
      for (final r in rows) {
        out.add(SyncItem(
            source: r['m0'] as String,
            kind: t.kind,
            item: r['m1'] as String,
            at: r['m2'] as int,
            data: {for (final c in t.columns) c: r['c_$c']}));
      }
    }
    // Anything left waiting without a row of its own has nothing to say.
    if (out.isEmpty) _db.execute('UPDATE sync_meta SET dirty = 0 WHERE dirty = 1');
    return out;
  }

  /// A change made while the last one was on its way stays waiting.
  void markSent(List<SyncItem> items) => _transaction(() {
        final st = _db.prepare('UPDATE sync_meta SET dirty = 0 WHERE source = ? AND kind = ? AND item = ? AND at = ?');
        for (final i in items) {
          st.execute([i.source, i.kind, i.item, i.at]);
        }
        st.dispose();
      });

  /// Puts changes from the account in place where they are newer. Returns the kinds that changed.
  Set<String> takeIn(List<SyncItem> items) {
    final changed = <String>{};
    _transaction(() {
      _setState('applying', '1');
      for (final i in items) {
        final t = _tracked.where((t) => t.kind == i.kind).firstOrNull;
        if (t == null || (t.shared && i.source != 'all')) continue;
        final known = _db.select(
            'SELECT at FROM sync_meta WHERE source = ? AND kind = ? AND item = ?', [i.source, i.kind, i.item]);
        if (known.isNotEmpty && (known.first['at'] as int) >= i.at) continue;
        final keys = _parts(i.item, t.keys.length);
        if (keys == null) continue;
        final names = [if (!t.shared) 'source', ...t.keys], values = [if (!t.shared) i.source, ...keys];
        if (i.deleted) {
          _db.execute('DELETE FROM ${t.table} WHERE ${names.map((n) => '$n = ?').join(' AND ')}', values);
        } else {
          // A row from a stranger version of the app may lack something; it is left alone.
          if (t.columns.any((c) => !i.data.containsKey(c) || (i.data[c] is! num && i.data[c] is! String))) continue;
          final all = [...names, ...t.columns];
          _db.execute('INSERT OR REPLACE INTO ${t.table}(${all.join(', ')}) VALUES(${List.filled(all.length, '?').join(', ')})',
              [...values, for (final c in t.columns) i.data[c]]);
        }
        _db.execute('INSERT OR REPLACE INTO sync_meta VALUES(?,?,?,?,?,0)',
            [i.source, i.kind, i.item, i.at, i.deleted ? 1 : 0]);
        changed.add(i.kind);
      }
      _setState('applying', null);
    });
    return changed;
  }

  /// Splits a name from its end, since only the first part can hold the mark itself.
  static List<String>? _parts(String item, int n) {
    if (n == 1) return [item];
    final all = item.split('|');
    if (all.length < n) return null;
    // Progress is the one name whose last part comes from the source.
    if (item.startsWith('movie|') || item.startsWith('series|')) return [all.first, all.skip(1).join('|')];
    final head = all.length - n + 1;
    return [all.take(head).join('|'), ...all.skip(head)];
  }

  /// Leaves nothing of the last account's viewer on this device.
  void clearMarks() => _transaction(() {
        _setState('applying', '1');
        for (final t in _tracked) {
          if (t.table != 'settings') _db.execute('DELETE FROM ${t.table}');
        }
        _db.execute('DELETE FROM lb_films; DELETE FROM watch_log; DELETE FROM delays; DELETE FROM sync_meta');
        _setState('applying', null);
        _setState('cursor', null);
        _setState('user', null);
        _seed();
      });

  /// Everything here counts as unsent again, for an account that starts empty.
  void forgetAccount() => _transaction(() {
        _db.execute('DELETE FROM sync_meta WHERE deleted = 1; UPDATE sync_meta SET dirty = 1');
        _setState('cursor', null);
        _setState('user', null);
      });
}
