import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart' hide Category;

import '../data/account_client.dart';
import '../data/grouping.dart' show qualityOf;
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import 'hear.dart';
import 'lineup.dart';

/// The way into a friend's hall, step by step.
enum VisitStep {
  film('الفلم موجود باشتراكك'),
  place('توصل لنفس اللحظة');

  const VisitStep(this.label);
  final String label;
}

/// A guest's side: finds the film in this subscription, lines the two copies up, then keeps saying what the host does.
class Visit extends ChangeNotifier {
  Visit(this.app, this.host);
  final AppState app;
  final Viewer host;
  Street get _street => app.street;

  VisitStep step = VisitStep.film;

  /// Why it can't go on, in words for the viewer.
  String? problem;

  /// Set once everything fits: what to play, and how it lies against the host's copy.
  ({Title title, List<Episode> episodes, int index})? found;
  Lineup line = const Lineup();
  Show? show;
  List<Viewer> seats = const [];
  bool closed = false, over = false, ready = false;
  String? _print, _item;
  double _printStart = 0;
  Timer? _timer;
  bool _busy = false, _wants = false, _settled = false;

  /// The host moved on to another film, episode or copy.
  bool moved = false;
  String? _word;

  /// Something to tell the viewer, once.
  String? takeWord() {
    final w = _word;
    _word = null;
    return w;
  }

  /// Where this device's copy should stand now.
  double? get target => show == null ? null : line.ours(show!.placeAt(_street.clock.now));

  Future<void> _beat() async {
    if (_busy || over) return;
    _busy = true;
    try {
      final r = await _street.sit(host.id, ready: ready, wants: _wants && _print == null);
      if (over) return;
      if (r['closed'] == true) {
        closed = true;
      } else {
        final s = Show.fromJson(r['show'] as Map<String, dynamic>);
        // Another film or copy: what was lined up no longer holds.
        if (_item != null && s.item != _item) moved = true;
        _item = s.item;
        show = s;
        seats = viewers(r['seats']);
        if (r['print'] case final Map<String, dynamic> p?) {
          _print = p['codes'] as String;
          _printStart = (p['start'] as num).toDouble();
        }
      }
    } on AccountException catch (e) {
      if (e.problem == AccountProblem.signedOut) closed = true;
    } finally {
      _busy = false;
      if (!over) notifyListeners();
    }
  }

  /// While the film stands still, its start must not be missed.
  void _run() {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ready && show?.playing == false ? 500 : 1000), () async {
      await _beat();
      if (!over) _run();
    });
  }

  void _fail(String words) {
    if (over) return;
    problem = words;
    notifyListeners();
  }

  void _to(VisitStep s) {
    step = s;
    if (!over) notifyListeners();
  }

  Future<bool> _until(bool Function() ok, Duration limit) async {
    final end = DateTime.now().add(limit);
    while (!ok()) {
      if (over || closed || DateTime.now().isAfter(end)) return false;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return true;
  }

  /// Does everything there is to do before the film opens. True when it can.
  Future<bool> enter() async {
    problem = null;
    ready = false;
    found = null;
    _to(VisitStep.film);
    await _beat();
    _run();
    if (!await _until(() => show != null, const Duration(seconds: 20))) {
      _fail(closed ? '${host.name} مسدودة سينمته هسه' : 'ما كدرنا نوصل للسيرفر، تأكد من النت');
      return false;
    }
    final item = show!.item, about = show!.about;
    final copies = await _copies(about);
    if (over) return false;
    if (copies.isEmpty) {
      _fail(about.kind == TitleKind.movie ? '"${about.name}" مو موجود باشتراكك' : 'هاي الحلقة من "${about.name}" مو موجودة باشتراكك');
      return false;
    }
    _item = item;
    found = copies.first;
    _to(VisitStep.place);
    return true;
  }

  /// Once the film is open and says how long it is: copies of one length start together, and nothing more is needed.
  /// Otherwise their sounds are compared beside the film, when both subscriptions have room, and the film is moved into place.
  Future<void> settle(double seconds, Future<bool> Function() spare) async {
    final f = found, about = show?.about;
    if (_settled || f == null || about == null || seconds <= 0) return;
    _settled = true;
    if (about.seconds <= 0 || (about.seconds - seconds).abs() < 1.2) return;
    final speed = tempoOf(about.seconds, seconds);
    // The same film at another speed: its beginning is the best guess until the sound says more.
    if (speed != null && speed != 1) line = Lineup(tempo: speed);
    if (await spare() && !over) {
      _wants = true;
      final heard = await _until(() => _print != null, const Duration(seconds: 45));
      _wants = false;
      if (heard && await _compare(f, speed) || over) return;
    }
    _word = 'نسختك تختلف شوية عن نسخة ${host.name}. إذا أكو فرق، عدّله من زر الضبط';
    if (!over) notifyListeners();
  }

  Future<bool> _compare(({Title title, List<Episode> episodes, int index}) f, double? speed) async {
    final uri = f.episodes.isEmpty ? app.client!.movieUrl(f.title) : app.client!.episodeUrl(f.episodes[f.index]);
    // The print is a minute long; a piece from its middle leaves room for half a minute either way, and the others reach further.
    final middle = (_printStart + 20) / (speed ?? 1);
    for (final by in const [0, -45, 45]) {
      final at = max(0, middle + by).toDouble();
      final h = await hear(uri, at, 20);
      if (over || moved || h == null) return false;
      final l = await lineUp(h.sound, at, _print!, _printStart, hint: speed);
      if (over || moved) return false;
      if (l != null) {
        line = l;
        notifyListeners();
        return true;
      }
    }
    return false;
  }

  /// This subscription's copies of the film or the episode, the preferred one first.
  Future<List<({Title title, List<Episode> episodes, int index})>> _copies(ShowAbout a) async {
    if (app.client == null) return const [];
    final t = app.byKey(a.key) ?? app.inSource(a.wanted);
    if (!t.available) return const [];
    final best = app.bestVersion(t), quality = qualityOf(a.copy);
    // The host's very copy first, then one of its quality, then the preferred one.
    int rank(Title v) => a.copy.isNotEmpty && v.rawName == a.copy ? 0 : v.id == best.id ? 2 : a.copy.isNotEmpty && qualityOf(v.rawName) == quality ? 1 : 3;
    final all = [...app.versions(t)]..sort((x, y) => rank(x).compareTo(rank(y)));
    if (a.kind == TitleKind.movie) return [for (final v in all) (title: v, episodes: const <Episode>[], index: 0)];
    final out = <({Title title, List<Episode> episodes, int index})>[];
    for (final v in all.take(4)) {
      final list = (await app.details(v)).episodes;
      final i = list.indexWhere((e) => e.season == a.season && e.number == a.episode);
      if (i >= 0) out.add((title: v, episodes: list, index: i));
    }
    return out;
  }

  /// The film is on the screen.
  void seated() {
    if (ready) return;
    ready = true;
    unawaited(_beat());
  }

  /// Moves this copy against the host's, by hand.
  void nudge(double seconds) {
    line = Lineup(tempo: line.tempo, shift: line.shift - seconds * line.tempo, sure: line.sure);
    notifyListeners();
  }

  @override
  void dispose() {
    over = true;
    _timer?.cancel();
    unawaited(_street.leave(host.id).catchError((_) {}));
    super.dispose();
  }
}
