import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:cinema_phone/cinema_phone.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsFlutterBinding;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../data/xtream_client.dart';
import 'app_state.dart';
import 'matches.dart';
import 'prefs.dart';

/// Tells the viewer about new episodes, outside the app too. Android only.
class Bells {
  Bells(this.app);
  final AppState app;

  /// Set by tests, which run on a computer.
  @visibleForTesting
  static bool pretend = false;
  static bool get here => pretend || CinemaPhone.here;

  /// Whether the phone lets the app show notifications. Null until it has answered.
  bool? allowed;
  String get _source => app.source;
  AppLifecycleListener? _back;

  /// The series a pressed notification is about.
  final opened = ValueNotifier<String?>(null);

  bool get on => here && app.prefs.on(Flag.newEpisodes);

  Future<void> start() async {
    if (!CinemaPhone.here) return;
    CinemaPhone.onOpen(() => unawaited(_takeOpened()));
    _back ??= AppLifecycleListener(onResume: () => unawaited(refresh()));
    await _takeOpened();
    await refresh();
    await CinemaPhone.watch(on || app.matches.teams.isNotEmpty);
  }

  Future<void> _takeOpened() async {
    if (await CinemaPhone.opened() case final key?) opened.value = key;
  }

  /// The viewer may have changed it in the phone's own settings.
  Future<void> refresh() async {
    if (!CinemaPhone.here) return;
    final now = await CinemaPhone.mayNotify();
    if (now == allowed) return;
    allowed = now;
    app.changed();
  }

  bool rings(Title t) => on && app.store.rings(_source, t.key);

  Future<void> toggle(Title t) async {
    final ring = !rings(t);
    if (ring && !on) await turn(true);
    app.store.setBell(_source, t.key, ring);
    app.changed();
    if (ring) await _permit();
  }

  Future<void> turn(bool v) async {
    app.prefs.set(Flag.newEpisodes, v);
    await CinemaPhone.watch(v || app.matches.teams.isNotEmpty);
    if (v) await _permit();
  }

  /// Offered once, when there is a series to tell about.
  bool get due =>
      on && allowed == false && app.store.setting('bell_asked') == null && app.store.ringing(_source).isNotEmpty;

  Future<void> answer(bool yes) async {
    app.store.setSetting('bell_asked', '1');
    app.changed();
    if (yes) await _permit();
  }

  /// Asks for notifications about the viewer's teams.
  Future<void> forTeams() async {
    if (!CinemaPhone.here) return;
    await CinemaPhone.watch(true);
    await _permit();
  }

  Future<void> _permit() async {
    if (allowed == true) return;
    app.store.setSetting('bell_asked', '1');
    if (CinemaPhone.here) allowed = await CinemaPhone.askToNotify();
    app.changed();
  }

  /// The viewer is looking at this series, so what it holds now is no news.
  Future<void> saw(Title t) async {
    if (!here || t.kind != TitleKind.series || !t.available) return;
    final source = _source;
    try {
      final d = await app.details(t);
      if (heardOf(d.episodes) case final last?) app.store.setHeard(source, t.key, last);
      await CinemaPhone.clear(t.key);
    } on XtreamException {
      // It will be news later.
    }
  }
}

/// The last episode of a series, as "season.episode". Specials come at any time and count only when there is nothing else.
String? heardOf(List<Episode> all) {
  final plain = all.where((e) => e.season > 0).toList();
  if (all.isEmpty) return null;
  final last = (plain.isEmpty ? all : plain).reduce((a, b) => _after(b, a.season, a.number) ? b : a);
  return '${last.season}.${last.number}';
}

bool _after(Episode e, int season, int number) => e.season > season || (e.season == season && e.number > number);

String newsText(List<Episode> fresh) {
  final last = fresh.last;
  return switch (fresh.length) {
    1 => 'نزلت الحلقة ${last.number} من الموسم ${last.season}',
    2 => 'نزلت حلقتين جديدات، آخرها الحلقة ${last.number} من الموسم ${last.season}',
    final n && <= 10 => 'نزلت $n حلقات جديدة، آخرها الحلقة ${last.number} من الموسم ${last.season}',
    final n => 'نزلت $n حلقة جديدة، آخرها الحلقة ${last.number} من الموسم ${last.season}',
  };
}

/// Asks the source about each series the viewer wants to hear of. Returns false when it could not be reached.
Future<bool> findNews(Store store, XtreamClient client, Future<void> Function(Title, String text) tell) async {
  final source = client.login.sourceKey;
  var failed = 0;
  for (final t in store.ringing(source)) {
    final Details d;
    try {
      d = await client.details(t);
    } on XtreamException {
      if (++failed == 3) return false;
      continue;
    }
    final last = heardOf(d.episodes);
    if (last == null) continue;
    final before = store.heard(source, t.key)?.split('.').map(int.parse).toList();
    store.setHeard(source, t.key, last);
    // The first look only learns where the series stands.
    if (before == null) continue;
    final fresh = [
      for (final e in d.episodes)
        if (e.season > 0 && _after(e, before[0], before[1]) && !store.hasSeen(source, t.key, e.season, e.number)) e,
    ];
    if (fresh.isNotEmpty) await tell(t, newsText(fresh));
  }
  return failed == 0;
}

/// Started by Android a few times a day, with the app closed.
@pragma('vm:entry-point')
Future<void> lookForEpisodes() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  var ok = true;
  Store? store;
  try {
    store = Store.open(p.join((await getApplicationSupportDirectory()).path, 'library.sqlite'));
    final kept = await const FlutterSecureStorage().read(key: AppState.loginKey);
    if (kept != null && Prefs(store, () {}).on(Flag.newEpisodes)) {
      final client = XtreamClient(XtreamLogin.fromJson(jsonDecode(kept) as Map<String, dynamic>));
      ok = await findNews(store, client, (t, text) => CinemaPhone.notify(key: t.key, title: t.name, text: text));
      client.close();
    }
    await remindFrom(store);
  } catch (_) {
    ok = false;
  } finally {
    store?.close();
  }
  await CinemaPhone.workDone(ok);
}
