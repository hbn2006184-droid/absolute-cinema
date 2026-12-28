import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

/// Stands between the player and a film's source, on this device only, and keeps the last part of what goes through.
/// So the film can be listened to a second time without asking the source for anything again.
/// It lives in an isolate of its own, where nothing on the screen can hold it up.
class Tap {
  Tap._(this._isolate, this._ask, this.film, this._heard);
  final Isolate _isolate;
  final SendPort _ask;

  /// Where the player finds the film.
  final Uri film;
  final String _heard;
  bool _closed = false;

  /// Takes away what a player left behind when the app was closed in the middle of a film.
  static Future<void> sweep(String folder) async {
    try {
      await for (final d in Directory(folder).list()) {
        final name = d.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (d is! Directory || !name.startsWith('tap') || name.startsWith('tap${pid}_')) continue;
        if (DateTime.now().difference((await d.stat()).modified) > const Duration(minutes: 10)) await d.delete(recursive: true);
      }
    } on FileSystemException {
      // Nothing there, or still in use.
    }
  }

  /// [folder] holds what is kept, and is emptied at the end.
  static Future<Tap?> open(Uri source, {required String agent, required String folder, int keep = 384 << 20}) async {
    final back = ReceivePort();
    try {
      final isolate = await Isolate.spawn(_main, (back.sendPort, '$source', agent, folder, keep), errorsAreFatal: false);
      final m = await back.first.timeout(const Duration(seconds: 5)) as List;
      return Tap._(isolate, m[0] as SendPort, Uri.parse(m[1] as String), m[2] as String);
    } catch (_) {
      back.close();
      return null;
    }
  }

  /// A stretch of the kept part between two moments, for a second player. Null when it is not there.
  Future<Stretch?> stretch(double from, double to) async {
    if (_closed) return null;
    final back = ReceivePort();
    _ask.send((back.sendPort, from, to));
    final r = await back.first.timeout(const Duration(seconds: 8), onTimeout: () => null);
    back.close();
    if (r is! List) return null;
    return Stretch(Uri.parse('$_heard/${r[0]}'), begins: r[1] as double?, track: r[2] as int?);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _ask.send(null);
    // It leaves by itself once its files are gone.
    Timer(const Duration(seconds: 3), () => _isolate.kill(priority: Isolate.immediate));
  }

  static Future<void> _main((SendPort, String, String, String, int) about) async {
    final (tell, source, agent, folder, keep) = about;
    final work = _Work(Uri.parse(source), agent, _Kept(folder, keep));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final r = Random.secure(), key = [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    server.listen((q) => unawaited(work.answer(q, key)));
    final asked = ReceivePort();
    final here = 'http://127.0.0.1:${server.port}/$key';
    final name = Uri.parse(source).pathSegments.lastOrNull ?? 'film';
    tell.send([asked.sendPort, '$here/film/$name', '$here/heard']);
    await for (final m in asked) {
      if (m == null) break;
      final (SendPort to, double a, double b) = m as (SendPort, double, double);
      List<Object?>? found;
      try {
        found = work.find(a, b);
      } catch (_) {
        // Damaged or unknown: nothing to hear.
      }
      to.send(found);
    }
    asked.close();
    work.close();
    await server.close(force: true);
  }
}

/// Where a second player finds a stretch of sound.
class Stretch {
  const Stretch(this.uri, {this.begins, this.track});
  final Uri uri;

  /// The moment its sound begins with. Null when the player is to go to the moment by itself.
  final double? begins;

  /// Which of the film's sounds that is about, counted from 1.
  final int? track;
}

class _Piece {
  _Piece(this.start, this.path) : file = File(path).openSync(mode: FileMode.write);
  final int start;
  final String path;
  final RandomAccessFile file;
  int length = 0;
  int get end => start + length;
  void drop() {
    file.closeSync();
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // The folder is emptied later.
    }
  }
}

/// Parts of a file by their place in it, the newest first when two hold the same place.
class _Kept {
  _Kept(String folder, this.most) : _dir = Directory('$folder/tap${pid}_${DateTime.now().microsecondsSinceEpoch}')..createSync(recursive: true);
  final Directory _dir;
  final int most;
  static const _size = 16 << 20;
  final pieces = <_Piece>[];
  int total = 0, whole = 0;
  var _n = 0;

  /// The film's own heading and index are never thrown away.
  int heading = 8 << 20;

  void add(int at, List<int> bytes) {
    var p = pieces.lastOrNull;
    if (p == null || p.end != at || p.length >= _size) {
      pieces.add(p = _Piece(at, '${_dir.path}/${_n++}'));
      while (total > most) {
        final i = pieces.indexWhere((x) => x.start >= heading && (whole == 0 || x.start < whole - (32 << 20)));
        if (i < 0 || i >= pieces.length - 1) break;
        total -= pieces[i].length;
        pieces.removeAt(i).drop();
      }
    }
    p.file
      ..setPositionSync(p.length)
      ..writeFromSync(bytes);
    p.length += bytes.length;
    total += bytes.length;
  }

  _Piece? _at(int at) {
    for (var i = pieces.length - 1; i >= 0; i--) {
      if (pieces[i].start <= at && at < pieces[i].end) return pieces[i];
    }
    return null;
  }

  /// Up to [n] bytes from [at], fewer where the kept part ends.
  Uint8List read(int at, int n) {
    final out = BytesBuilder(copy: false);
    while (n > 0) {
      final p = _at(at);
      if (p == null) break;
      final part = (p.file..setPositionSync(at - p.start)).readSync(min(n, p.end - at));
      if (part.isEmpty) break;
      out.add(part);
      at += part.length;
      n -= part.length;
    }
    return out.takeBytes();
  }

  /// How far everything is there without a hole.
  int reach(int at) {
    for (var p = _at(at); p != null; p = _at(at)) {
      at = p.end;
    }
    return at;
  }

  void close() {
    for (final p in pieces) {
      p.drop();
    }
    pieces.clear();
    try {
      _dir.deleteSync(recursive: true);
    } on FileSystemException {
      // The system clears its temporary folder.
    }
  }
}

class _Work {
  _Work(this.source, this.agent, this.kept);
  final Uri source;
  final String agent;
  final _Kept kept;
  Uri? _moved;
  HttpClient? _line;
  final _clusters = <int>[];
  int _tail = 0, _tailAt = -1;
  final _plans = <int, List<(int, int)>>{};
  var _plan = 0;

  void close() {
    _line?.close(force: true);
    kept.close();
  }

  Future<void> answer(HttpRequest q, String key) async {
    final way = q.uri.pathSegments;
    try {
      if (way.length < 3 || way[0] != key || (q.method != 'GET' && q.method != 'HEAD')) {
        q.response.statusCode = 404;
        await q.response.close();
      } else if (way[1] == 'film') {
        await _film(q);
      } else {
        await _again(q, int.parse(way[2]));
      }
    } catch (_) {
      try {
        await q.response.close();
      } catch (_) {
        // The player has gone.
      }
    }
  }

  static int _from(HttpRequest q) => int.tryParse(RegExp(r'bytes=(\d+)-').firstMatch(q.headers.value('range') ?? '')?[1] ?? '') ?? 0;

  Future<HttpClientResponse> _ask(HttpClient line, Uri to, String? range) async {
    final r = await line.getUrl(to);
    r.persistentConnection = false;
    r.headers
      ..set('user-agent', agent)
      ..set('accept-encoding', 'identity')
      ..set('accept', '*/*');
    if (range != null) r.headers.set('range', range);
    return r.close();
  }

  /// Hands the film through as it comes. The source never sees more than one line at a time.
  Future<void> _film(HttpRequest q) async {
    _line?.close(force: true);
    final line = _line = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    // The bare line to the player: only that tells at once when he hangs up.
    final to = await q.response.detachSocket(writeHeaders: false);
    void over() => line.close(force: true);
    unawaited(to.done.then((_) => over(), onError: (_) => over()));
    to.listen((_) {}, onDone: over, onError: (_) => over());
    try {
      final range = q.headers.value('range');
      var up = await _ask(line, _moved ?? source, range);
      // A place that worked once may be over, and a source with one line may not have seen yet that the last is closed.
      for (var i = 0; i < 3 && up.statusCode >= 400 && up.statusCode != 416 && identical(line, _line); i++) {
        _moved = null;
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 700));
        up = await _ask(line, source, range);
      }
      if (up.redirects.isNotEmpty) {
        var at = source;
        for (final r in up.redirects) {
          at = at.resolveUri(r.location);
        }
        _moved = at;
      }
      to.write(_head(up.statusCode, {
        for (final h in const ['content-type', 'content-range', 'accept-ranges']) h: up.headers.value(h),
        'content-length': up.contentLength < 0 ? null : '${up.contentLength}',
      }));
      final part = RegExp(r'bytes (\d+)-\d+/(\d+)').firstMatch(up.headers.value('content-range') ?? '');
      var at = up.statusCode == 206 ? int.tryParse(part?[1] ?? '') ?? _from(q) : 0;
      if (up.statusCode < 300) kept.whole = int.tryParse(part?[2] ?? '') ?? (up.statusCode == 200 ? max(0, up.contentLength) : kept.whole);
      await for (final bytes in up) {
        if (!identical(line, _line)) break;
        if (up.statusCode < 300) {
          kept.add(at, bytes);
          _spot(at, bytes);
          at += bytes.length;
        }
        to.add(bytes);
        await to.flush();
      }
      await to.flush();
      await to.close();
    } finally {
      over();
      to.destroy();
    }
  }

  static String _head(int status, Map<String, String?> about) => [
        'HTTP/1.1 $status ${status < 300 ? 'OK' : 'No'}',
        for (final e in about.entries)
          if (e.value != null) '${e.key}: ${e.value}',
        'connection: close',
        '',
        '',
      ].join('\r\n');

  /// Notes where the parts of a Matroska film begin: 1F 43 B6 75.
  void _spot(int at, List<int> b) {
    var w = _tailAt == at ? _tail : 0;
    for (var i = 0; i < b.length; i++) {
      w = ((w << 8) | b[i]) & 0xffffffff;
      if (w == 0x1f43b675) _clusters.add(at + i - 3);
    }
    _tail = w;
    _tailAt = at + b.length;
  }

  /// What was asked for by [find]: whole parts one after another, or any place of the kept file.
  Future<void> _again(HttpRequest q, int plan) async {
    final parts = _plans[plan], from = _from(q);
    if (parts == null && (kept.whole == 0 || kept.read(from, 1).isEmpty)) {
      q.response.statusCode = 416;
      return q.response.close();
    }
    final to = await q.response.detachSocket(writeHeaders: false);
    var gone = false;
    unawaited(to.done.then((_) => gone = true, onError: (_) => gone = true));
    to.listen((_) {}, onDone: () => gone = true, onError: (_) => gone = true);
    try {
      to.write(parts != null
          ? _head(200, {'content-type': 'video/x-matroska', 'content-length': '${parts.fold(0, (n, p) => n + p.$2 - p.$1)}'})
          : _head(206, {
              'accept-ranges': 'bytes',
              'content-range': 'bytes $from-${kept.whole - 1}/${kept.whole}',
              'content-length': '${kept.whole - from}',
            }));
      for (var (a, b) in parts ?? [(from, kept.whole)]) {
        while (a < b && !gone) {
          final bytes = kept.read(a, min(1 << 16, b - a));
          // Less than promised is all there is.
          if (bytes.isEmpty) return;
          to.add(bytes);
          await to.flush();
          a += bytes.length;
        }
      }
    } finally {
      to.destroy();
    }
  }

  List<Object?>? find(double from, double to) {
    final head = kept.read(0, 16);
    if (head.length < 16) return null;
    if (head[0] == 0x1a && head[1] == 0x45) return _matroska(from, to);
    if (latin1.decode(head.sublist(4, 8)) == 'ftyp') return [_plan++, null, null];
    return null;
  }

  List<Object?>? _matroska(double from, double to) {
    final starts = _clusters.toSet().toList()..sort();
    final first = starts.where((c) => _Ebml(kept, c).cluster != null).firstOrNull;
    if (first == null || kept.reach(0) < first) return null;
    kept.heading = max(kept.heading, first);
    final film = _Heading(kept, first);
    if (film.sound == null) return null;
    int? begin;
    var end = 0;
    for (final c in starts) {
      if (kept.read(c, 1).isEmpty) continue;
      final t = _Ebml(kept, c).cluster;
      if (t == null) continue;
      final at = t * film.scale;
      if (at < from - .001 && begin == null) continue;
      if (at > to) {
        end = end == 0 ? 0 : c;
        break;
      }
      // Only as far as nothing is missing.
      if (begin != null && kept.reach(begin) < c) break;
      begin ??= c;
      end = kept.reach(c);
    }
    if (begin == null || end <= begin) return null;
    final sounds = _firstSound(begin, end, film);
    if (sounds == null) return null;
    _plans
      ..removeWhere((k, _) => k < _plan - 4)
      ..[_plan] = [(0, first), (begin, end)];
    return [_plan++, sounds, film.track];
  }

  /// The moment of the first sound in the stretch.
  double? _firstSound(int at, int end, _Heading film) {
    var base = 0.0;
    while (at < end) {
      final e = _Ebml(kept, at);
      if (e.id == 0) return null;
      switch (e.id) {
        case 0x1f43b675:
          base = (e.cluster ?? 0) * film.scale;
          at = e.body;
        case 0xa0:
          at = e.body;
        case 0xa3 || 0xa1:
          final b = kept.read(e.body, 12);
          if (b.length < 12) return null;
          final (track, n) = _Ebml.size(b, 0);
          if (track == film.sound) return base + ByteData.sublistView(b).getInt16(n) * film.scale;
          at = e.body + e.length;
        default:
          at = e.body + e.length;
      }
    }
    return null;
  }
}

/// One element of a Matroska film.
class _Ebml {
  factory _Ebml(_Kept k, int at) {
    final b = k.read(at, 40);
    if (b.isEmpty || b[0] == 0) return const _Ebml._(0, 0, 0, null);
    final n = _lead(b[0]);
    if (n > 4 || b.length < n + 8) return const _Ebml._(0, 0, 0, null);
    var id = 0;
    for (var i = 0; i < n; i++) {
      id = (id << 8) | b[i];
    }
    final (length, m) = size(b, n);
    // A cluster says its moment first, at most behind a check sum.
    int? time;
    if (id == 0x1f43b675) {
      for (var i = n + m, k = 0; k < 3 && i < b.length - 9; k++) {
        final idn = _lead(b[i]);
        final (l, s) = size(b, i + idn);
        final body = i + idn + s;
        if (b[i] == 0xe7 && l <= 8 && body + l <= b.length) {
          time = 0;
          for (var j = 0; j < l; j++) {
            time = (time! << 8) | b[body + j];
          }
          break;
        }
        if (b[i] != 0xbf && b[i] != 0xec) break;
        i = body + l;
      }
    }
    return _Ebml._(id, at + n + m, length < 0 ? 1 << 60 : length, time);
  }
  const _Ebml._(this.id, this.body, this.length, this.cluster);
  final int id, body, length;

  /// The moment of a cluster, or null when this is none.
  final int? cluster;

  static int _lead(int b) {
    var n = 1;
    for (var m = 0x80; m > 0 && b & m == 0; m >>= 1) {
      n++;
    }
    return n;
  }

  /// A length and how many bytes say it; less than 0 when it is left open.
  static (int, int) size(Uint8List b, int at) {
    if (at >= b.length) return (0, 1);
    final n = _lead(b[at]);
    if (n > 8 || at + n > b.length) return (0, 1);
    var v = n == 8 ? 0 : b[at] & ((1 << (8 - n)) - 1), open = n == 8 || v == (1 << (8 - n)) - 1;
    for (var i = 1; i < n; i++) {
      v = (v << 8) | b[at + i];
      open = open && b[at + i] == 0xff;
    }
    return (open ? -1 : v, n);
  }
}

/// What the beginning of a Matroska film says about its time and its sounds.
class _Heading {
  _Heading(_Kept k, int end) {
    int number(_Ebml e) => k.read(e.body, min(8, e.length)).fold(0, (a, b) => (a << 8) | b);
    void walk(int at, int stop) {
      while (at < stop) {
        final e = _Ebml(k, at);
        if (e.id == 0) return;
        switch (e.id) {
          case 0x18538067 || 0x1549a966 || 0x1654ae6b: // the film, its facts, its tracks
            walk(e.body, min(stop, e.body + e.length));
          case 0x2ad7b1:
            scale = number(e) / 1e9;
          case 0xae:
            _number = _kind = 0;
            _usual = true;
            walk(e.body, min(stop, e.body + e.length));
            if (_kind == 2) {
              _sounds++;
              if (sound == null || (_usual && !_found)) {
                sound = _number;
                track = _sounds;
                _found = _usual;
              }
            }
          case 0xd7:
            _number = number(e);
          case 0x83:
            _kind = number(e);
          case 0x88:
            _usual = number(e) != 0;
        }
        at = e.body + e.length;
      }
    }

    walk(0, end);
  }

  /// Seconds in one step of its clock.
  double scale = .001;

  /// The number of its usual sound, and which one that is among the sounds.
  int? sound, track;
  int _number = 0, _kind = 0, _sounds = 0;
  bool _usual = true, _found = false;
}
