import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/theme.dart' show appVersion;

/// Keeps the installed app current: finds a newer version, fetches it quietly, and installs it when the viewer says so.
class Updates {
  Updates(this._changed, {http.Client? client, Future<Directory> Function()? folder, bool? enabled, this.current = appVersion})
      : _http = client ?? http.Client(),
        _folder = folder ?? getTemporaryDirectory,
        enabled = enabled ?? Platform.isWindows;
  final void Function() _changed;
  final http.Client _http;
  final Future<Directory> Function() _folder;
  final bool enabled;
  final String current;
  static const _base = 'https://xieiyjhwaojchxbamhgd.supabase.co/storage/v1/object/public/app-updates';

  bool busy = false, hushed = false;

  /// Null until asked; then whether this is the newest version, or false when the server did not answer.
  bool? newest;
  bool failed = false;

  /// The version downloaded, checked and waiting.
  String? ready;
  String notes = '';
  double progress = 0;
  File? _file;
  String _sha = '';
  Timer? _timer;

  void start() {
    if (!enabled) return;
    unawaited(check());
    _timer ??= Timer.periodic(const Duration(hours: 4), (_) => unawaited(check()));
  }

  void close() => _timer?.cancel();

  void hush() {
    hushed = true;
    _changed();
  }

  static bool isNewer(String a, String than) {
    List<int> parts(String v) => [for (final x in v.split('.')) int.tryParse(x) ?? 0];
    final x = parts(a), y = parts(than);
    for (var i = 0; i < 3; i++) {
      final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
      if (c != 0) return c > 0;
    }
    return false;
  }

  Future<void> check() async {
    if (!enabled || busy) return;
    busy = true;
    failed = false;
    _changed();
    try {
      final r = await _http
          .get(Uri.parse('$_base/latest.json?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw const HttpException('no answer');
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final version = j['version'] as String, file = j['file'] as String, sha = j['sha256'] as String;
      newest = !isNewer(version, current);
      if (!newest! && ready != version) {
        // Only a plain name from our own folder is ever fetched.
        if (!RegExp(r'^[\w.-]+\.exe$').hasMatch(file)) throw const FormatException('name');
        await _fetch(file, sha, (j['size'] as num).toInt());
        ready = version;
        notes = (j['notes'] as String? ?? '').trim();
        hushed = false;
      }
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      progress = 0;
      _changed();
    }
  }

  Future<void> _fetch(String name, String sha, int size) async {
    final dir = Directory(p.join((await _folder()).path, 'absolute_cinema_update'));
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, name));
    if (!await _matches(file, sha)) {
      await for (final old in dir.list()) {
        try {
          await old.delete(recursive: true);
        } on FileSystemException {
          // Still open somewhere; the next version clears it.
        }
      }
      final r = await _http.send(http.Request('GET', Uri.parse('$_base/$name'))).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw const HttpException('no file');
      final part = File('${file.path}.part');
      final out = part.openWrite();
      var got = 0;
      try {
        await for (final bytes in r.stream.timeout(const Duration(seconds: 60))) {
          got += bytes.length;
          if (got > size) throw const FormatException('size');
          out.add(bytes);
          final now = got / size;
          if (now - progress > .02) {
            progress = now;
            _changed();
          }
        }
      } finally {
        await out.close();
      }
      if (!await _matches(part, sha)) throw const FormatException('content');
      await part.rename(file.path);
    }
    _file = file;
    _sha = sha;
  }

  static Future<bool> _matches(File f, String sha) async =>
      await f.exists() && '${await sha256.bind(f.openRead()).first}' == sha;

  /// Starts the installer, which waits for this app to close and opens the new one. Returns false when it can't.
  Future<bool> install({Future<void> Function(String file, List<String> args)? run}) async {
    final f = _file;
    if (f == null || !await _matches(f, _sha)) {
      ready = null;
      _changed();
      unawaited(check());
      return false;
    }
    const args = ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/UPDATE=1'];
    try {
      await (run ?? (file, args) => Process.start(file, args, mode: ProcessStartMode.detached))(f.path, args);
    } on ProcessException {
      return false;
    }
    return true;
  }
}
