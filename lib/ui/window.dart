import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../data/store.dart';
import '../state/updates.dart';

/// Esc on an opened page: ends full screen first, then goes back.
class EscapeOut extends StatelessWidget {
  const EscapeOut({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
          unawaited(AppWindow.full.value ? AppWindow.setFull(false) : Navigator.of(context).maybePop());
          return KeyEventResult.handled;
        },
        child: child,
      );
}

/// The window's size state, shared by the whole app and the players.
abstract final class AppWindow {
  static final full = ValueNotifier<bool>(false);
  static bool _busy = false;
  static const _channel = MethodChannel('absolute_cinema/window');

  static Future<void> setFull(bool on) async {
    if (!Platform.isWindows || _busy || full.value == on) return;
    _busy = true;
    try {
      full.value = on;
      await _channel.invokeMethod<void>('setFullScreen', on);
    } finally {
      _busy = false;
    }
  }

  static Future<void> toggle() => setFull(!full.value);

  /// F11 works on every page, whatever has the keyboard.
  static void watchKeys() => HardwareKeyboard.instance.addHandler((e) {
        final f11 = e.physicalKey == PhysicalKeyboardKey.f11 || e.logicalKey == LogicalKeyboardKey.f11;
        if (e is! KeyDownEvent || !f11) return false;
        unawaited(toggle());
        return true;
      });

  /// Hands over to the installer of a new version, which opens the app again.
  static Future<void> update(Updates updates) async {
    if (updates.phone) {
      if (updates.ready == null) await updates.check(fetch: true);
      // Android asks the viewer, and closes the app itself.
      if (updates.ready != null) await updates.install();
      return;
    }
    if (await updates.install()) exit(0);
  }

  /// Opens the way the window was left.
  static Future<void> restore(Store store) async {
    windowManager.addListener(_Remember(store));
    if (store.setting('window') != 'normal') await windowManager.maximize();
  }
}

class _Remember with WindowListener {
  _Remember(this.store);
  final Store store;
  @override
  void onWindowMaximize() {
    if (!AppWindow.full.value) store.setSetting('window', 'max');
  }

  @override
  void onWindowUnmaximize() {
    if (!AppWindow.full.value) store.setSetting('window', 'normal');
  }
}
