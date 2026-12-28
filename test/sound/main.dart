// Can the player's own sound be compared without opening the subscription a second time?
// flutter build windows -t test/sound/main.dart
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:absolute_cinema/sync/soundprint.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

const film = String.fromEnvironment('FILM', defaultValue: 'http://127.0.0.1:8099/series/a/b/7.mkv');
final lines = <String>[];
void say(String s) {
  lines.add(s);
  debugPrint(s);
}

String player_(Player p) => '${p.state.track.video.id}/${p.state.track.audio.id} ${p.state.tracks.audio.length}';
NativePlayer _n(Player p) => p.platform as NativePlayer;

/// Everything [file] says between two moments, as plain sound, decoded as fast as it comes.
Future<Int16List> _hear(String file, String out, {double? start, double? length}) async {
  final p = Player(), n = _n(p), w = Stopwatch()..start();
  for (final e in {
    'ao': 'pcm', 'ao-pcm-file': out, 'ao-pcm-waveheader': 'no', 'vid': 'no', 'sid': 'no', 'untimed': 'yes', //
    'audio-samplerate': '8000', 'audio-channels': 'mono', 'audio-format': 's16', 'gapless-audio': 'no',
    if (start != null) 'start': '$start', if (length != null) 'length': '$length',
  }.entries) {
    await n.setProperty(e.key, e.value);
  }
  final done = Completer<void>();
  p.stream.completed.listen((d) {
    if (d && !done.isCompleted) done.complete();
  });
  p.stream.error.listen((e) => say('error: $e'));
  await p.open(Media(file));
  await done.future.timeout(const Duration(seconds: 60), onTimeout: () => say('did not end'));
  say('heard in ${w.elapsedMilliseconds} ms, ao ${await n.getProperty('current-ao')}');
  await p.dispose();
  final b = await File(out).readAsBytes();
  say('${b.length / 16000} seconds of sound');
  return Int16List.sublistView(b, 0, b.length & ~1);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const SizedBox());
  final dir = Directory('${(await getTemporaryDirectory()).path}/sound_try')..createSync(recursive: true);
  String at(String name) => '${dir.path}/$name';
  try {
    final host = Player(), h = _n(host);
    host.stream.error.listen((e) => say('host error: $e'));
    // The machine that runs this has no loudspeaker.
    await h.setProperty('ao', 'null');
    await h.setProperty('vid', 'auto');
    await host.open(Media(film));
    await Future<void>.delayed(const Duration(seconds: 3));
    await host.seek(const Duration(seconds: 100));
    await Future<void>.delayed(const Duration(seconds: 25));
    say('time ${await h.getProperty('time-pos')}, tracks ${player_(host)}, muxers ${(await h.getProperty('mpv-version'))} ffmpeg ${await h.getProperty('ffmpeg-version')}');
    final now = double.parse(await h.getProperty('time-pos'));
    say('host at $now, cache ${await h.getProperty('demuxer-cache-duration')} s ahead');
    say('state ${await h.getProperty('demuxer-cache-state')}');
    for (final ext in ['mkv', 'ts', 'mp4', 'nut']) {
      final f = File(at('dump.$ext'));
      if (f.existsSync()) f.deleteSync();
      await h.command(['dump-cache', '${now - 20}', '${now + 20}', f.path]);
      await Future<void>.delayed(const Duration(seconds: 2));
      say('dump $ext ${f.existsSync() ? f.lengthSync() : 'nothing'}');
    }
    final dump = ['mkv', 'ts', 'mp4', 'nut'].map((e) => at('dump.$e')).where((f) => File(f).existsSync() && File(f).lengthSync() > 10000).firstOrNull;
    final mine = dump == null ? null : await _hear(dump, at('host.raw'));
    await host.dispose();
    // The friend listens to 20 seconds before his film opens.
    final his = await _hear(film, at('friend.raw'), start: 110, length: 20);
    if (mine != null) {
      final w = Stopwatch()..start();
      final a = Soundprint.of(mine), b = Soundprint.of(his);
      final m = findSound(b, a);
      say('match ${m?.at} s into the dump, wrong ${m?.wrong}, next ${m?.next}, sure ${m?.sure}, ${w.elapsedMilliseconds} ms');
      say('expected about ${110 - (now - 20)}');
    }
  } catch (e) {
    say('failed: $e');
  }
  File('sound.txt').writeAsStringSync(lines.join('\n'));
  exit(0);
}
