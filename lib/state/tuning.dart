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
