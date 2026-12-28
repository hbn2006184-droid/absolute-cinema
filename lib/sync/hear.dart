import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'soundprint.dart';
import 'tap.dart';

/// A stretch of a film's sound, and how long the whole film is.
class Heard {
  const Heard(this.sound, this.seconds);
  final Int16List sound;
  final double seconds;
}

var _count = 0;

/// Listens to what [tap] kept of a film between two moments, without a picture, a loudspeaker or a word to the source.
/// Gives where the sound begins, too. Null when it could not be heard.
Future<(double, Heard)?> hearKept(Tap tap, double from, double to) async {
  final s = await tap.stretch(from, to);
  if (s == null) return null;
  final h = await _hear(s.uri, start: s.begins == null ? from : null, length: to - from, track: s.track);
  return h == null ? null : (s.begins ?? from, h);
}

Future<Heard?> _hear(Uri film, {double? start, double? length, int? track, Duration limit = const Duration(seconds: 20)}) async {
  final dir = await Directory(p.join((await getTemporaryDirectory()).path, 'absolute_cinema_sound')).create(recursive: true);
  final out = File(p.join(dir.path, 'heard${pid}_${_count++}.raw'));
  final player = Player();
  final done = Completer<bool>();
  final subs = [
    player.stream.completed.listen((d) {
      if (d && !done.isCompleted) done.complete(true);
    }),
    // Its words can hold the address, so they are left alone.
    player.stream.error.listen((_) {
      Timer(const Duration(seconds: 3), () {
        if (!done.isCompleted) done.complete(false);
      });
    }),
  ];
  try {
    final n = player.platform;
    if (n is! NativePlayer) return null;
    for (final e in {
      'ao': 'pcm', 'ao-pcm-file': out.path, 'ao-pcm-waveheader': 'no', 'vid': 'no', 'sid': 'no', 'untimed': 'yes', //
      'audio-samplerate': '${Soundprint.rate}', 'audio-channels': 'mono', 'audio-format': 's16', 'gapless-audio': 'no',
      if (start != null) 'start': '$start',
      if (length != null) 'length': '$length',
      if (track != null) 'aid': '$track',
    }.entries) {
      await n.setProperty(e.key, e.value);
    }
    await player.open(Media('$film'));
    if (!await done.future.timeout(limit, onTimeout: () => false)) return null;
    final seconds = player.state.duration.inMilliseconds / 1000;
    await player.dispose();
    final bytes = await out.readAsBytes();
    // Much less than asked for says nothing.
    if (bytes.length < Soundprint.rate * 2 * 9) return null;
    return Heard(Int16List.sublistView(bytes, 0, bytes.length & ~1), seconds);
  } catch (_) {
    return null;
  } finally {
    for (final s in subs) {
      unawaited(s.cancel());
    }
    try {
      await player.dispose();
    } catch (_) {
      // Closed already.
    }
    try {
      if (out.existsSync()) out.deleteSync();
    } on FileSystemException {
      // The next one clears it.
    }
  }
}

/// A print as text, for the way to a friend.
Future<String> printText(Int16List sound) => Isolate.run(() {
      final p = Soundprint.of(sound);
      final all = ByteData(p.codes.length * 4 + p.weights.length);
      for (var i = 0; i < p.codes.length; i++) {
        all.setUint32(i * 4, p.codes[i], Endian.little);
        all.setUint8(p.codes.length * 4 + i, p.weights[i]);
      }
      return base64.encode(gzip.encode(all.buffer.asUint8List()));
    });

Soundprint readPrint(String text) {
  final bytes = Uint8List.fromList(gzip.decode(base64.decode(text)));
  final n = bytes.length ~/ 5, view = ByteData.sublistView(bytes);
  return Soundprint(
      Uint32List.fromList([for (var i = 0; i < n; i++) view.getUint32(i * 4, Endian.little)]), Uint8List.sublistView(bytes, n * 4, n * 5));
}
