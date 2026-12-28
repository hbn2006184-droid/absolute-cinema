// What of hearing a film without a loudspeaker works on this device? Says it all in the log.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

// ignore: avoid_print
void say(String s) => print('HEAR $s');

Future<void> attempt(String name, String film, Map<String, String> about) async {
  final out = File('${(await getTemporaryDirectory()).path}/$name.raw');
  final p = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.v)), n = p.platform as NativePlayer, w = Stopwatch()..start();
  final done = Completer<String>();
  p.stream.completed.listen((d) => d && !done.isCompleted ? done.complete('completed') : null);
  p.stream.error.listen((e) => say('$name error $e'));
  p.stream.log.listen((l) {
    if (RegExp(r'^(ao|af|ad|cplayer|autoconvert|swresample|file|global)').hasMatch(l.prefix) || l.level == 'error' || l.level == 'warn') {
      say('$name [${l.prefix}] ${l.text.trim()}');
    }
  });
  for (final e in {'ao-pcm-file': out.path, ...about}.entries) {
    try {
      await n.setProperty(e.key, e.value);
      final back = await n.getProperty(e.key);
      if (back != e.value) say('$name ${e.key}=${e.value} reads "$back"');
    } catch (x) {
      say('$name ${e.key} threw $x');
    }
  }
  await p.open(Media(film));
  final how = await done.future.timeout(const Duration(seconds: 25), onTimeout: () => 'timed out');
  say('$name RESULT $how in ${w.elapsedMilliseconds} ms, ao "${await n.getProperty('current-ao')}", at ${await n.getProperty('time-pos')}, file ${out.existsSync() ? out.lengthSync() : 'none'}');
  await p.dispose();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const SizedBox());
  const film = 'http://10.0.2.2:8099/film.mkv';
  const small = {'audio-samplerate': '8000', 'audio-channels': 'mono', 'audio-format': 's16'};
  const base = {'ao': 'pcm', 'ao-pcm-waveheader': 'no', 'vid': 'no', 'start': '20', 'length': '20'};
  await attempt('all', film, {...base, 'sid': 'no', 'untimed': 'yes', 'gapless-audio': 'no', ...small});
  await attempt('timed', film, {...base, ...small});
  await attempt('plain', film, {...base, 'untimed': 'yes'});
  await attempt('null', film, {'ao': 'null', 'ao-null-untimed': 'yes', 'vid': 'no', 'start': '20', 'length': '20'});
  say('END');
}
