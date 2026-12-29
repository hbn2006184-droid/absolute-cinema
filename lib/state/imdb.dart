import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import 'app_state.dart';

/// What people on IMDb think of a title.
typedef Score = ({double rating, int votes});

/// IMDb's ratings, from the file it gives out for personal use. The file is kept on the device and looked into there.
/// Without it, or for a title it does not hold, the rating that was there before stays.
class Imdb extends ChangeNotifier {
  Imdb(this.app);
  final AppState app;

  static final _source = Uri.https('datasets.imdbws.com', '/title.ratings.tsv.gz');
  static const _fresh = Duration(days: 7);

  /// Fewer votes than this say nothing.
  static const _least = 20;

  /// One number for each title, in order: its IMDb number, its votes, and its rating in tenths.
  Int64List _all = Int64List(0);
  Map<String, int> _numbers = {};
  bool get ready => _all.isNotEmpty;

  Future<void> start() async {
    _numbers = app.store.imdbNumbers();
    try {
      final file = File(p.join((await getApplicationSupportDirectory()).path, 'imdb.bin'));
      if (file.existsSync()) await _read(file);
      if (_all.isEmpty || DateTime.now().difference(file.lastModifiedSync()) > _fresh) {
        await fetch(file);
        await _read(file);
      }
    } catch (_) {
      // Tried again the next time the app opens; what was there before still holds.
    }
  }

  Future<void> _read(File file) async {
    final bytes = await file.readAsBytes();
    if (bytes.length < 8 || bytes.length % 8 != 0) return;
    _all = Int64List.view(Uint8List.fromList(bytes).buffer);
    notifyListeners();
  }

  /// Brings the file and packs it, away from the thread that draws.
  static Future<int> fetch(File to) {
    final path = to.path, source = _source;
    return Isolate.run(() async {
      final http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final r = await (await http.getUrl(source)).close().timeout(const Duration(seconds: 30));
        if (r.statusCode != 200) throw HttpException('${r.statusCode}');
        final lines = r.timeout(const Duration(seconds: 30)).transform(gzip.decoder).transform(utf8.decoder).transform(const LineSplitter());
        final all = await pack(lines);
        // Far too few means that the file is not what it was.
        if (all.length < 100000) throw const FormatException();
        final part = File('$path.part');
        await part.writeAsBytes(all.buffer.asUint8List(all.offsetInBytes, all.lengthInBytes), flush: true);
        await part.rename(path);
        return all.length;
      } finally {
        http.close(force: true);
      }
    });
  }

  static Future<Int64List> pack(Stream<String> lines) async {
    final out = <int>[];
    await for (final l in lines) {
      final a = l.split('\t');
      if (a.length != 3 || !a[0].startsWith('tt')) continue;
      final id = int.tryParse(a[0].substring(2)), rating = double.tryParse(a[1]), votes = int.tryParse(a[2]);
      if (id == null || rating == null || votes == null || votes < _least) continue;
      out.add(id << 32 | votes.clamp(0, (1 << 24) - 1) << 8 | (rating * 10).round());
    }
    return Int64List.fromList(out)..sort();
  }

  @visibleForTesting
  void pose(Int64List all, [Map<String, int>? numbers]) {
    _all = all;
    _numbers = numbers ?? _numbers;
  }

  Score? _at(int? id) {
    if (id == null || id == 0) return null;
    var low = 0, high = _all.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1, v = _all[mid], at = v >> 32;
      if (at == id) return (rating: (v & 0xFF) / 10, votes: (v >> 8) & 0xFFFFFF);
      at < id ? low = mid + 1 : high = mid - 1;
    }
    return null;
  }

  /// The rating, when the title's number is known already.
  Score? known(Title t) => _at(_numbers[t.key]);

  /// The same, and finds out the number of a title on the screen that is still unknown; listeners hear of it.
  Score? of(Title t) {
    if (!ready || app.tmdb == null) return null;
    if (_numbers[t.key] case final n?) return _at(n);
    if (_asked.add(t.key)) {
      _wait.add(t);
      // Someone who scrolls past hundreds wants those that stand on the screen now.
      if (_wait.length > 90) _asked.remove(_wait.removeAt(0).key);
      _run();
    }
    return null;
  }

  final _asked = <String>{};
  final _wait = <Title>[];
  int _running = 0;
  Timer? _tell;

  void _run() {
    while (_running < 4 && _wait.isNotEmpty) {
      _running++;
      unawaited(_learn(_wait.removeLast()).whenComplete(() {
        _running--;
        _run();
      }));
    }
  }

  Future<void> _learn(Title t, {int? tmdb}) async {
    final db = app.tmdb;
    if (db == null) return;
    try {
      final id = tmdb ?? (app.client == null ? null : app.store.match(app.source, t.key)) ?? await db.find(t, keep: false);
      final n = id == null ? 0 : await db.imdbNumber(t.kind, id);
      _numbers[t.key] = n;
      app.store.setImdbNumber(t.key, n);
      // Several come together, and the page is drawn once for them.
      if (n > 0) _tell ??= Timer(const Duration(milliseconds: 250), () {
        _tell = null;
        notifyListeners();
      });
    } catch (_) {
      // No connection: asked again when the app opens next.
    }
  }

  /// Waits for the answer, but not for long.
  Future<Score?> ask(Title t, {int? tmdb}) async {
    if (!ready) return null;
    if (!_numbers.containsKey(t.key)) await _learn(t, tmdb: tmdb).timeout(const Duration(seconds: 3), onTimeout: () {});
    return known(t);
  }

  /// The viewer chose another match for this title.
  void forget(Title t) {
    _numbers.remove(t.key);
    _asked.remove(t.key);
    app.store.forgetImdbNumber(t.key);
  }

  @override
  void dispose() {
    _tell?.cancel();
    super.dispose();
  }
}
