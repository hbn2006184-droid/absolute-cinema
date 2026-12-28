import 'dart:convert';

import 'package:media_kit/media_kit.dart';

import 'prefs.dart';

/// Tells the player which sound and subtitle language to start with.
Future<void> preferLanguages(Player player, Prefs prefs) async {
  final native = player.platform;
  if (native is! NativePlayer) return;
  const codes = {'ar': 'ar,ara', 'en': 'en,eng'};
  await native.setProperty('alang', codes[prefs.get(Pick.audioLang)] ?? '');
  await native.setProperty('slang', codes[prefs.get(Pick.subLang)] ?? '');
}

Future<void> setDelays(Player player, double subs, double audio) async {
  final native = player.platform;
  if (native is! NativePlayer) return;
  await native.setProperty('sub-delay', '$subs');
  await native.setProperty('audio-delay', '$audio');
}

/// Where the player stands, in seconds, finer than it tells by itself.
Future<double?> placeOf(Player player) => _number(player, 'time-pos');

/// How many seconds are loaded past that.
Future<double?> aheadOf(Player player) => _number(player, 'demuxer-cache-duration');

Future<double?> _number(Player player, String what) async {
  final native = player.platform;
  if (native is! NativePlayer) return null;
  try {
    return double.tryParse(await native.getProperty(what));
  } catch (_) {
    return null;
  }
}

/// The picture's size and frames in a second, such as "1080p · 25". Empty when nothing is on screen.
Future<String> pictureOf(Player player) async {
  final w = player.state.width ?? 0, h = player.state.height ?? 0;
  if (w <= 0 || h <= 0) return '';
  double? frames;
  final native = player.platform;
  if (native is NativePlayer) {
    try {
      frames = double.tryParse(await native.getProperty('container-fps'));
    } catch (_) {
      // Some streams don't say.
    }
  }
  return pictureName(w, h, frames);
}

/// The subtitle and the sound playing now, by number; "no" when there is none.
Future<(String, String)> chosenTracks(Player player) async {
  final native = player.platform;
  if (native is! NativePlayer) return ('', '');
  try {
    return (await native.getProperty('sid'), await native.getProperty('aid'));
  } catch (_) {
    return ('', '');
  }
}

/// By width first: a wide film in 1080p has fewer lines than its name says.
String pictureName(int width, int height, [double? frames]) {
  final name = width >= 3200 || height >= 1800
      ? '4K'
      : width >= 2300 || height >= 1300
          ? '1440p'
          : width >= 1700 || height >= 1000
              ? '1080p'
              : width >= 1100 || height >= 700
                  ? '720p'
                  : '${height}p';
  return frames == null || frames < 1 || frames > 240 ? name : '$name · ${frames.round()}';
}

final _introName = RegExp(r'\b(intro|opening|op|recap|previously)\b|مقدمة|شارة|ملخص', caseSensitive: false);

/// Intros and recaps the file itself marks as chapters.
Future<List<(Duration, Duration)>> introsIn(Player player) async {
  final native = player.platform;
  if (native is! NativePlayer) return const [];
  try {
    return parseIntros(await native.getProperty('chapter-list'));
  } catch (_) {
    return const [];
  }
}

List<(Duration, Duration)> parseIntros(String text) {
  if (text.isEmpty) return const [];
  final json = jsonDecode(text);
  if (json is! List) return const [];
  final list = json.whereType<Map<String, dynamic>>().toList();
  Duration at(int i) => Duration(milliseconds: (((list[i]['time'] as num?) ?? 0) * 1000).round());
  return [
    for (var i = 0; i + 1 < list.length; i++)
      if (_introName.hasMatch('${list[i]['title'] ?? ''}') && at(i + 1) - at(i) < const Duration(minutes: 5))
        (at(i), at(i + 1)),
  ];
}
