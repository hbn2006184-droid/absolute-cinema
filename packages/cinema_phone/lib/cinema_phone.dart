import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// What the app asks of an Android phone. Everywhere else each request quietly does nothing.
abstract final class CinemaPhone {
  static const _channel = MethodChannel('absolute_cinema/phone');
  static const _work = MethodChannel('absolute_cinema/work');
  static bool get here => Platform.isAndroid;

  static Future<T?> _ask<T>(String what, [Object? about]) async {
    if (!here) return null;
    try {
      return await _channel.invokeMethod<T>(what, about);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// The phone's make and model.
  static Future<String> name() async => await _ask<String>('name') ?? '';

  static Future<bool> mayNotify() async => await _ask<bool>('mayNotify') ?? false;

  /// Asks the viewer once; Android stops showing the question after two refusals, so its settings open instead.
  static Future<bool> askToNotify() async => await _ask<bool>('askToNotify') ?? false;

  static Future<void> notify({required String key, required String title, required String text}) =>
      _ask<void>('notify', {'key': key, 'title': title, 'text': text});
  static Future<void> clear(String key) => _ask<void>('clear', key);

  /// Notifications for later, shown by the phone with the app open or closed. One with the same key is replaced;
  /// one whose time has passed is left out.
  static Future<void> remind(List<({String key, String title, String text, DateTime at})> all) => _ask<void>('remind', [
        for (final r in all) {'key': r.key, 'title': r.title, 'text': r.text, 'at': r.at.millisecondsSinceEpoch},
      ]);

  /// Looks for new episodes a few times a day, open or closed.
  static Future<void> watch(bool on) => _ask<void>('watch', on);

  /// Looks once, [after] some seconds.
  static Future<void> watchNow({int after = 0}) => _ask<void>('watchNow', after);

  /// The notification that opened the app, read once.
  static Future<String?> opened() => _ask<String>('opened');

  /// Told when a notification is pressed while the app is open.
  static void onOpen(void Function() then) {
    if (!here) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') then();
    });
  }

  /// Plays a short sound that comes with the app.
  static Future<void> sound(String asset) => _ask<void>('sound', asset);

  /// Reads a square code with the camera. Null when the viewer turned back.
  static Future<String?> scan(String hint) => _ask<String>('scan', hint);

  /// Hands a downloaded version to Android, which asks the viewer before replacing the app.
  static Future<bool> install(String file) async => await _ask<bool>('install', file) ?? false;

  /// Ends a look made while the app was closed.
  static Future<void> workDone(bool ok) => _work.invokeMethod<void>('done', ok);
}
