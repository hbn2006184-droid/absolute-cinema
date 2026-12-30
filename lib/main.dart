import 'dart:io';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import 'core/theme.dart';
import 'data/store.dart';
import 'state/app_state.dart';
import 'ui/first_run.dart';
import 'ui/login_page.dart';
import 'ui/shell.dart';
import 'ui/logo.dart';
import 'ui/phone.dart';
import 'ui/phone_player.dart';
import 'ui/widgets.dart';
import 'ui/window.dart';
// Holds what Android starts while the app is closed.
import 'state/bells.dart' show lookForEpisodes;
import 'state/prefs.dart';
import 'core/place.dart';

/// Kept in the built app, though only Android calls it.
@pragma('vm:entry-point')
const backgroundWork = lookForEpisodes;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  Place.second = Platform.isWindows && args.contains(Place.flag);
  final dir = await Place.support();
  final store = Store.open(p.join(dir.path, 'library.sqlite'));
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    final options = WindowOptions(size: const Size(1440, 880), minimumSize: const Size(640, 480), center: true, title: Place.second ? '$appName 2' : appName, backgroundColor: C.bg);
    AppWindow.watchKeys();
    await windowManager.waitUntilReadyToShow(options, () async {
      await AppWindow.restore(store);
      await windowManager.show();
      await windowManager.focus();
    });
  }
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  // Tablets turn freely; phones stay upright outside the players.
  if (Phone.device && view.physicalSize.shortestSide / view.devicePixelRatio < 600) await PhoneScreen.stand();
  final state = AppState(store);
  runApp(CinemaApp(state: state));
  // For a shortcut that opens straight into full screen.
  if (args.contains('--fullscreen')) await AppWindow.setFull(true);
  await state.init();
}

class CinemaApp extends StatelessWidget {
  const CinemaApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: Builder(builder: (context) {
          return MaterialApp(
            title: appName,
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            scrollBehavior: const DragScroll(),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const _Start(),
          );
        }),
      );
}

class _Start extends StatelessWidget {
  const _Start();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Intro(
      ready: s.ready,
      play: s.prefs.on(Flag.intro),
      child: !s.ready
          ? const SizedBox()
          : !s.welcomed
              ? const WelcomePage()
              : !s.hasProfile
                  ? const ProfilePage()
                  : s.client == null
                      ? const LoginPage()
                      : s.firstLoad || s.summary
                          ? const ReadyPage()
                          : Shell(key: ValueKey(s.source)),
    );
  }
}
