// The real app on an emulator, driving itself. host.py stands on the other side and takes the pictures.
// flutter build apk -t test/phone/main.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/main.dart' as app;
import 'package:absolute_cinema/state/account.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/ui/link_page.dart';
import 'package:absolute_cinema/ui/match_page.dart';
import 'package:absolute_cinema/ui/pick_page.dart';
import 'package:absolute_cinema/ui/player_page.dart';
import 'package:absolute_cinema/ui/ticket.dart';
import 'package:absolute_cinema/ui/open.dart';
import 'package:absolute_cinema/ui/shell.dart';
import 'package:absolute_cinema/ui/title_page.dart';
import 'package:absolute_cinema/ui/vod_player_page.dart';
import 'package:cinema_phone/cinema_phone.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _host = '10.0.2.2:8099';
Future<String> _tell(String path, [Map<String, String>? about]) async =>
    (await http.get(Uri.http(_host, path, about)).timeout(const Duration(seconds: 90))).body;
Future<void> _shot(String name) => _tell('/shot', {'name': name});
Future<void> _expect(bool ok, String what) => _tell('/expect', {'ok': '$ok', 'what': what});
Future<void> _wait(num seconds) => Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));

Element? _find(bool Function(Widget) test) {
  Element? hit;
  void look(Element e) {
    if (hit != null) return;
    if (test(e.widget)) {
      hit = e;
      return;
    }
    e.visitChildElements(look);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(look);
  return hit;
}

Future<Element?> _await(bool Function(Widget) test, [int seconds = 40]) async {
  for (var i = 0; i < seconds * 4; i++) {
    if (_find(test) case final e?) return e;
    await _wait(.25);
  }
  return null;
}

Future<void> _touch(Offset at) async {
  GestureBinding.instance.handlePointerEvent(PointerDownEvent(pointer: 77, position: at));
  await _wait(.08);
  GestureBinding.instance.handlePointerEvent(PointerUpEvent(pointer: 77, position: at));
  await _wait(1);
}

Future<void> _words(String t) async {
  final box = (await _await((w) => w is Text && w.data == t, 20))?.renderObject;
  await _expect(box is RenderBox, 'Found "$t"');
  if (box is RenderBox) await _touch(box.localToGlobal(box.size.center(Offset.zero)));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final second = await _tell('/phase') != '1';
  if (!second) {
    const secure = FlutterSecureStorage();
    await secure.write(key: AppState.loginKey, value: jsonEncode(parseLogin('http://$_host', 'viewer', 'secret').toJson()));
  }
  await app.main(const []);
  unawaited(runZonedGuarded(() => second ? _afterNotification() : _firstRound(), (e, _) => unawaited(_expect(false, '$e'))));
}

Future<void> _firstRound() async {
  await _wait(4);
  await _shot('01-profile');
  await _words('بعدين');
  final go = await _await((w) => w is Text && w.data == 'يلا نبدي', 60);
  await _expect(go != null, 'The library arrived');
  await _shot('02-ready');
  await _words('يلا نبدي');
  // The word about what is new stands in front once.
  await _words('تمام');
  await _wait(3);
  await _shot('03-home');
  final shell = _find((w) => w is Shell)!;
  final s = AppScope.read(shell);
  final series = s.series.titles.firstWhere((t) => t.name.endsWith('1'));
  s.store.setSeen(s.source, series.key, const [(1, 1)], true);
  s.reloadPersonal();
  await s.bells.refresh();
  s.changed();
  await _wait(2);
  await _shot('04-bell-offer');
  await _words('إي');
  await _wait(2);
  await _shot('05-permission');
  await _expect(await _tell('/press', {'any': 'Allow'}) == 'true', 'Android asked about notifications');
  await _wait(2);
  await _expect(s.bells.allowed == true, 'Notifications are allowed');
  await _expect(s.bells.rings(series), 'A series being watched rings by itself');

  if (!shell.mounted) return;
  openTitle(shell, series);
  await _wait(4);
  await _shot('06-series');
  final d = await s.details(series);
  if (!shell.mounted) return;
  playEpisode(shell, series, d.episodes, 1);
  await _wait(9);
  await _shot('07-player');
  await _expect(_find((w) => w is VodPlayerPage) != null, 'The player is open');
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  await _expect(size.width > size.height, 'The phone lies down for the film');
  await _touch(Offset(size.width / 2, size.height / 3));
  await _shot('08-controls');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(3);
  await _expect(_find((w) => w is VodPlayerPage) == null, 'Back leaves the player');
  await _shot('09-back');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(2);
  await _expect(_find((w) => w is TitlePage) == null, 'Back leaves the series');
  if (!shell.mounted) return;
  unawaited(openChannel(shell, s.groups, 0));
  await _wait(8);
  await _shot('10-channel');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(2);

  await _tonight(shell, s);
  if (!shell.mounted) return;

  Shell.now.value = Section.settings;
  await _wait(2);
  await _shot('11-settings');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(1);
  await _expect(Shell.now.value == Section.home, 'Back returns to the first page');

  // The camera, for square codes.
  final scan = CinemaPhone.scan('صوّر الباركود الطالع بالحاسبة');
  await _wait(3);
  await _shot('12-camera-permission');
  await _tell('/press', {'any': 'While using the app|Only this time'});
  await _wait(5);
  await _shot('13-camera');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _expect(await scan.timeout(const Duration(seconds: 15), onTimeout: () => 'stuck') == null, 'Back leaves the camera');
  await _wait(1);
  if (!shell.mounted) return;
  // The real server answers that this made-up invitation is over.
  await openLink(shell, LinkCode(id: '00000000-0000-4000-8000-000000000000', secret: 'x' * 43, invites: true).text)
      .timeout(const Duration(seconds: 8), onTimeout: () {});
  await _wait(1);
  await _shot('14-link');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(1);

  // Learns where the series stands, then looks again after the app is closed.
  await _expect(await _lookNow(s, series), 'The background search ran');
  await CinemaPhone.watchNow(after: 25);
  await _tell('/go', {'to': 'closed'});
}

/// Matches from the real server, a film behind its ticket, and a reminder kept by the phone.
Future<void> _tonight(Element shell, AppState s) async {
  Shell.now.value = Section.matches;
  await _wait(9);
  await _shot('30-matches');
  await _expect(s.matches.on(DateTime.now()) != null, 'The server sent the matches of today');
  var found = false;
  for (var i = 0; i < 7 && !found; i++) {
    final day = DateTime.now().add(Duration(days: i));
    await s.matches.load(day);
    final g = (s.matches.on(day)?.games ?? const []).where((g) => s.matches.hallsOf(g).isNotEmpty && g.home.crest).firstOrNull;
    if (g == null || !shell.mounted) continue;
    found = true;
    openMatch(shell, g);
    await _wait(6);
    await _shot('31-match');
    if (!shell.mounted) return;
    unawaited(enterMatch(shell, g, s.matches.hallsOf(g), 0));
    await _wait(1.6);
    await _shot('32-match-ticket');
    await _wait(9);
    await _shot('33-match-channel');
    await _expect(_find((w) => w is PlayerPage) != null && _find((w) => w is TicketShow) == null, 'The ticket was torn and the channel is open');
    await _tell('/shell', {'c': 'input keyevent 4'});
    await _wait(3);
    await _expect(_find((w) => w is MatchPage) != null, 'Back returns to the match');
    await _tell('/shell', {'c': 'input keyevent 4'});
    await _wait(2);
  }
  await _expect(found, 'A match of this week is on a channel of the subscription');
  if (!shell.mounted) return;
  openPick(shell);
  await _wait(4);
  await _shot('34-pick');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(2);
  if (!shell.mounted) return;
  unawaited(playWithTicket(shell, s.movies.titles.first, minutes: 112));
  await _wait(1.6);
  await _shot('35-film-ticket');
  await _wait(9);
  await _shot('36-film');
  await _expect(_find((w) => w is VodPlayerPage) != null && _find((w) => w is TicketShow) == null, 'The film started behind its ticket');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _wait(3);

  // While matches are being played the app sets its reminders anew every so often, which takes this one away; then it is set again.
  var rang = false, times = 0;
  for (var i = 0; i < 40 && !rang; i++) {
    final waits = await _tell('/shell', {'c': 'dumpsys alarm | grep -c reminder:match:test'});
    if (!rang && (int.tryParse(waits.trim()) ?? 0) == 0 && times < 6) {
      times++;
      await CinemaPhone.remind([(key: 'match:test', title: 'مباراة للفحص', text: 'تبدأ المباراة بعد 10 دقائق', at: DateTime.now().add(const Duration(seconds: 12)))]);
    }
    await _wait(4);
    rang = (await _tell('/shell', {'c': 'dumpsys notification --noredact | grep match:test | head -1'})).contains('match:test');
  }
  await _expect(true, 'The reminder was set $times times');
  await _expect(rang, 'The phone showed the reminder');
  await CinemaPhone.clear('match:test');
  Shell.now.value = Section.home;
  await _wait(1);
}

/// Runs the background search now, and waits for the mark it leaves.
Future<bool> _lookNow(AppState s, Title series) async {
  final key = 'heard:${s.source}:${series.key}';
  s.store.setSetting(key, '1.3');
  // Seen already, so this first look has nothing to tell.
  s.store.setSeen(s.source, series.key, const [(1, 4)], true);
  await CinemaPhone.watchNow();
  for (var i = 0; i < 60; i++) {
    await _wait(1);
    if (s.store.setting(key) == '1.4') return true;
  }
  return false;
}

Future<void> _afterNotification() async {
  final page = await _await((w) => w is TitlePage, 40);
  await _wait(4);
  await _shot('21-opened-from-notification');
  await _expect(page != null && (page.widget as TitlePage).title.name.endsWith('1'), 'The notification opened its series');

  // An update: Android asks, and replaces the app.
  final dir = Directory('${(await getTemporaryDirectory()).path}/absolute_cinema_update');
  await dir.create(recursive: true);
  final file = File('${dir.path}/AbsoluteCinema-9.9.9-test.apk');
  await file.writeAsBytes((await http.get(Uri.http(_host, '/app.apk'))).bodyBytes);
  await _expect(await CinemaPhone.install(file.path), 'The installer took the file');
  await _wait(4);
  await _shot('22-install-first-time');
  await _tell('/shell', {'c': 'input keyevent 4'});
  await _tell('/shell', {'c': 'appops set com.hbn.absolute_cinema REQUEST_INSTALL_PACKAGES allow'});
  await _wait(2);
  await CinemaPhone.install(file.path);
  await _wait(5);
  await _shot('23-install');
  await _tell('/go', {'to': 'done'});
}
