// Opens the real player on Windows with a film made on the spot, for the pictures in player.yml.
// flutter build windows -t test/play/main.dart
import 'dart:async';
import 'dart:io';

import 'package:absolute_cinema/core/theme.dart';
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/data/matches_client.dart';
import 'package:absolute_cinema/state/matches.dart';
import 'package:absolute_cinema/ui/match_page.dart';
import 'package:absolute_cinema/ui/open.dart';
import 'package:absolute_cinema/ui/shell.dart';
import 'package:absolute_cinema/ui/ticket.dart';
import 'package:absolute_cinema/ui/widgets.dart' show Btn;
import 'package:absolute_cinema/ui/window.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

const _show = Title(kind: TitleKind.series, id: '1', key: 'series/sample/2026', name: 'مسلسل تجريبي', year: 2026, categoryId: '1');

const _film = Title(kind: TitleKind.movie, id: '7', key: 'movie/sample/2026', name: 'فلم تجريبي', year: 2026, categoryId: '1', ext: 'mkv');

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
      TitleKind.movie: [_film],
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
  } else if (args.contains('--ticket')) {
    // How long each picture took while the ticket moved, for the notes of the run.
    final slow = <int>[];
    SchedulerBinding.instance.addTimingsCallback((all) => slow.addAll([for (final f in all) (f.buildDuration + f.rasterDuration).inMilliseconds]));
    Timer(const Duration(seconds: 4), () {
      final list = [...slow]..sort();
      if (list.isNotEmpty) File('frames.txt').writeAsStringSync('${list.length} pictures, half under ${list[list.length ~/ 2]} ms, nine of ten under ${list[list.length * 9 ~/ 10]} ms, the slowest ${list.last} ms');
    });
    unawaited(playWithTicket(context, _film, minutes: 112));
  } else if (args.contains('--opening')) {
    // Two episodes with one opening: the first is only heard, in the second the button has to come, and to land beside the end of it.
    final said = StringBuffer();
    final two = [for (var i = 1; i < 3; i++) Episode(id: '2$i', season: 1, number: i, title: 'حلقة', ext: 'mkv')];
    T? find<T>(bool Function(Widget) fits, T Function(Element) give) {
      T? got;
      void look(Element e) {
        if (got == null && fits(e.widget)) got = give(e);
        if (got == null) e.visitChildElements(look);
      }

      WidgetsBinding.instance.rootElement?.visitChildElements(look);
      return got;
    }

    Player? player() => find((w) => w is Video, (e) => (e.widget as Video).controller.player);
    Btn? button(String text) => find((w) => w is Btn && w.text == text, (e) => e.widget as Btn);
    double at() => (player()?.state.position.inMilliseconds ?? 0) / 1000;
    playEpisode(context, _show, two, 0);
    await Future<void>.delayed(const Duration(seconds: 30));
    said.writeln('first ${button('تخطي المقدمة') == null ? 'quiet' : 'WRONG'} at ${at()}');
    if (context.mounted) Navigator.of(context).pop();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!context.mounted) return;
    playEpisode(context, _show, two, 1);
    for (var i = 0; i < 120 && button('تخطي المقدمة') == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    said.writeln('button ${button('تخطي المقدمة') != null} at ${at()}');
    button('تخطي المقدمة')?.onTap?.call();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    said.writeln('landed ${at()}');
    button('رجّعني')?.onTap?.call();
    await Future<void>.delayed(const Duration(milliseconds: 700));
    said.writeln('back ${at()}');
    File('opening.txt').writeAsStringSync('$said');
  } else if (args.contains('--match')) {
    final g = Game(id: 's1', sport: Sport.football, league: 's24', start: DateTime.now().subtract(const Duration(minutes: 33)), stage: Stage.live, hs: 1, as: 2,
        home: const Team(id: 's2', name: 'فولهام', color: 0xFFE9E5DF), away: const Team(id: 's3', name: 'أرسنال', color: 0xFFDB0007));
    unawaited(enterMatch(context, g, [Hall('bein:1', s.groups.first)], 0));
  } else {
    playEpisode(context, _show, (await s.details(_show)).episodes, 1);
  }
}
