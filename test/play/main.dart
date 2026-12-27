// Opens the real player on Windows with a film made on the spot, for the pictures in player.yml.
// flutter build windows -t test/play/main.dart
import 'dart:async';

import 'package:absolute_cinema/core/theme.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/ui/open.dart';
import 'package:absolute_cinema/ui/shell.dart';
import 'package:absolute_cinema/ui/window.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

const _show = Title(kind: TitleKind.series, id: '1', key: 'series/sample/2026', name: 'مسلسل تجريبي', year: 2026, categoryId: '1');

class _State extends AppState {
  _State(super.store);
  @override
  Future<Details> details(Title t) async => Details(
      plot: 'قصة تجريبية للفحص.',
      cast: const [Person('ممثل أول', role: 'شخصية'), Person('ممثل ثاني', role: 'شخصية')],
      episodes: [for (var i = 1; i < 9; i++) Episode(id: '$i', season: 1, number: i, title: 'حلقة تجريبية', ext: 'mkv')]);
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await windowManager.ensureInitialized();
  AppWindow.watchKeys();
  await windowManager.waitUntilReadyToShow(const WindowOptions(title: appName, backgroundColor: C.bg), () async {
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
  final s = _State(Store.memory())..client = XtreamClient(parseLogin('http://127.0.0.1:8099', 'a', 'b'));
  const cats = [Category('1', 'فحص')];
  s
    ..setProfile('فحص', 'owl')
    ..categories = cats
    ..ready = true
    ..apply(groupChannels([for (var i = 1; i < 6; i++) Channel(id: '$i', name: 'قناة $i HD', categoryId: '1')], cats), const {
      TitleKind.movie: [],
      TitleKind.series: [_show],
    }, const {TitleKind.movie: cats, TitleKind.series: cats});
  final page = GlobalKey();
  runApp(AppScope(
      state: s,
      child: MaterialApp(
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Shell(key: page))));
  await Future<void>.delayed(const Duration(seconds: 3));
  final context = page.currentContext!;
  if (!context.mounted) return;
  if (args.contains('--live')) {
    unawaited(openChannel(context, s.groups, 0));
  } else {
    playEpisode(context, _show, (await s.details(_show)).episodes, 1);
  }
}
