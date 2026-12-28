// Two real apps on one machine: one chose the film, the other walks in with another copy of it.
// flutter build windows -t test/together/main.dart, then run it with --host and with --guest.
import 'dart:async';
import 'dart:io';

import 'package:absolute_cinema/core/theme.dart';
import 'package:absolute_cinema/data/account_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/street.dart';
import 'package:absolute_cinema/sync/pretend.dart';
import 'package:absolute_cinema/ui/hall.dart';
import 'package:absolute_cinema/ui/open.dart';
import 'package:absolute_cinema/ui/vod_player_page.dart';
import 'package:absolute_cinema/ui/window.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

const _here = 'http://127.0.0.1:8097';

class _State extends AppState {
  _State(super.store) : super(accounts: AccountClient(base: _here));
  @override
  Future<Details> details(Title t) async => const Details(plot: 'قصة تجريبية للفحص.');
}

Player? _player() {
  Player? p;
  void look(Element e) {
    if (e.widget case final Video v) p = v.controller.player;
    if (p == null) e.visitChildElements(look);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(look);
  return p;
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await windowManager.ensureInitialized();
  AppWindow.watchKeys();
  final host = args.contains('--host');
  await windowManager.waitUntilReadyToShow(const WindowOptions(title: appName, backgroundColor: C.bg), () async {
    await windowManager.maximize();
    await windowManager.show();
    await windowManager.focus();
  });
  final s = _State(Store.memory())..client = XtreamClient(parseLogin(_here, host ? 'a' : 'c', 'b'));
  final film = Title(kind: TitleKind.movie, id: host ? '7' : '9', key: 'movie/sample/2026', name: 'فلم تجريبي', year: 2026, categoryId: '1', ext: 'mkv');
  const cats = [Category('1', 'فحص')];
  s
    ..setProfile(host ? 'علي' : 'حسين', host ? 'fox' : 'monkey')
    ..categories = cats
    ..ready = true
    ..apply(const [], {
      TitleKind.movie: [film],
      TitleKind.series: const [],
    }, const {TitleKind.movie: cats, TitleKind.series: cats});
  // ignore: invalid_use_of_visible_for_testing_member
  s.cloud.pose(
      Session(access: 'x', refresh: 'x', until: DateTime.now().add(const Duration(hours: 5)), user: host ? 'host' : 'guest', email: 'x@test.invalid'),
      [Device(id: '1', name: 'x', platform: 'windows', seen: DateTime.now())], const {});
  final page = GlobalKey();
  runApp(AppScope(
      state: s,
      child: MaterialApp(
          theme: buildTheme(),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(key: page))));
  await Future<void>.delayed(const Duration(seconds: 2));
  final context = page.currentContext!;
  if (!context.mounted) return;
  final log = File(host ? 'host.log' : 'guest.log').openWrite();
  Timer.periodic(const Duration(milliseconds: 250), (_) async {
    final p = _player();
    if (p == null) return log.writeln('${ServerClock.here()} none');
    final a = ServerClock.here();
    try {
      final at = await (p.platform as NativePlayer).getProperty('time-pos');
      log.writeln('${(a + ServerClock.here()) / 2} ${at.isEmpty ? 'none' : at} ${p.state.playing} ${p.state.rate}');
    } catch (_) {
      // Closed meanwhile.
    }
  });
  if (args.contains('--alone')) {
    // One viewer with the made-up friend: in his hall first, then as a host he walks in on.
    Pretend.begin = 60;
    final lines = <String>[];
    void write(String l) => File('alone.txt').writeAsStringSync((lines..add(l)).join('\n'));
    write('opened: ${await s.street.tryAlone(true)}');
    if (!context.mounted) return;
    unawaited(enterHall(context, Pretend.viewer));
    final began = ServerClock.here();
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final at = _player() == null ? null : double.tryParse(await (_player()!.platform as NativePlayer).getProperty('time-pos'));
      final show = s.street.pretend!.neighbour(0).show!;
      write('${(ServerClock.here() - began).toStringAsFixed(0)} s: ${at == null ? 'no film' : (at - show.placeAt(ServerClock.here())).toStringAsFixed(2)} ${show.playing ? '' : 'stopped'}');
    }
    if (!context.mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!context.mounted) return;
    unawaited(push(context, VodPlayerPage(state: s, title: film, episodes: const [], index: 0)));
    return;
  }
  if (!host) return unawaited(enterHall(context, const Viewer(id: 'host', name: 'علي', avatar: 'fox')));
  unawaited(push(context, VodPlayerPage(state: s, title: film, episodes: const [], index: 0)));
  Future<void> after(int seconds, Future<void> Function(Player) what) =>
      Future.delayed(Duration(seconds: seconds), () => what(_player()!));
  // While the guest watches: stopped, started again, moved, then closed.
  await after(60, (p) => p.pause());
  await after(8, (p) => p.play());
  await after(15, (p) => p.seek(const Duration(seconds: 200)));
  await after(25, (p) async {
    if (context.mounted) Navigator.of(context).pop();
  });
}
