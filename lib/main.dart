import 'dart:io';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/theme.dart';
import 'data/store.dart';
import 'state/app_state.dart';
import 'ui/login_page.dart';
import 'ui/shell.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    const options = WindowOptions(size: Size(1440, 880), minimumSize: Size(420, 240), center: true, title: appName);
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  final state = AppState(Store.open(p.join(dir.path, 'library.sqlite')));
  runApp(CinemaApp(state: state));
  await state.init();
}

class CinemaApp extends StatelessWidget {
  const CinemaApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AppScope(
        state: state,
        child: Builder(builder: (context) {
          final s = AppScope.of(context);
          return MaterialApp(
            title: appName,
            debugShowCheckedModeBanner: false,
            theme: buildTheme(s.accent),
            scrollBehavior: const DragScroll(),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: !s.ready
                ? const Scaffold(body: Center(child: CircularProgressIndicator()))
                : s.client == null
                    ? const LoginPage()
                    : const Shell(),
          );
        }),
      );
}
