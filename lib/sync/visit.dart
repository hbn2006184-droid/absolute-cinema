import 'dart:async';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' hide Category;

import '../data/account_client.dart';
import '../data/finder.dart';
import '../data/grouping.dart' show qualityOf;
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import 'hear.dart';
import 'lineup.dart';
import 'soundprint.dart';

/// The way into a friend's hall, step by step.
enum VisitStep {
  film('الفلم موجود باشتراكك'),
  place('توصل لنفس اللحظة');

  const VisitStep(this.label);
  final String label;
}

/// A guest's side: finds the film in this subscription, lines the two copies up, then keeps saying what the host does.
class Visit extends ChangeNotifier {
  Visit(this.app, this.host, {this.choose = false});
  final AppState app;

  /// The viewer said the film found last was the wrong one, so he is asked at once.
  final bool choose;
  final Viewer host;
  Street get _street => app.street;

  VisitStep step = VisitStep.film;

  /// Why it can't go on, in words for the viewer.
  String? problem;

  /// Titles of this subscription that may be the film, when it can't be told which. Null when there is nothing to choose.
  List<Title>? maybe;

  /// Set once everything fits: what to play, and how it lies against the host's copy.
  ({Title title, List<Episode> episodes, int index})? found;
  Lineup line = const Lineup();
  Show? show;
  List<Viewer> seats = const [];
  bool closed = false, over = false, ready = false;
  String? _print, _item;
  double _printStart = 0;
  Timer? _timer;
  bool _busy = false, _wants = false, _aligning = false;
  int _misses = 0;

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
    maybe = null;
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
      _fail(choose
          ? 'اختار "${about.name}" مثل ما مكتوب باشتراكك'
          : maybe == null
              ? 'لكينا "${about.name}" باشتراكك، بس ${about.season > 0 ? 'الموسم ${about.season} الحلقة ${about.episode}' : 'هاي الحلقة'} ما موجودة بيه'
              : maybe!.isEmpty
                  ? 'ما لكينا "${about.name}" باشتراكك. إذا موجود عندك باسم ثاني، دوّر عليه هنا'
                  : 'ما تأكدنا يا واحد هو "${about.name}" عندك، اختاره');
      return false;
    }
    _item = item;
    found = copies.first;
    _to(VisitStep.place);
    return true;
  }

  /// Lines the two copies up by their sound, from what both players have loaded anyway. Done once the film runs, again after the
  /// host has moved it far, and now and then, since a copy can miss a scene. [mine] listens to this copy between two moments.
  Future<void> align(double seconds, double ours, double ahead, Future<(double, Heard)?> Function(double from, double to) mine) async {
    if (_aligning || over || moved || show == null) return;
    _aligning = true;
    try {
      final speed = tempoOf(show!.about.seconds, seconds);
      // The same film at another speed: its beginning is the best guess until the sound says more.
      if (!line.sure && speed != null && speed != 1 && line.tempo == 1) line = Lineup(tempo: speed);
      _print = null;
      _wants = true;
      final came = await _until(() => _print != null, const Duration(seconds: 40));
      _wants = false;
      if (!came || over || moved) return _missed();
      final got = await mine(max(0, ours - 30), ours + min(ahead - 2, 60));
      if (got == null || over || moved) return _missed();
      final (from, heard) = got;
      const rate = Soundprint.rate, piece = 25 * rate;
      final all = heard.sound, places = <int>[];
      // From the middle outwards, so that a difference to either side is found.
      final middle = max(0, min(all.length - piece, ((ours - from) * rate).round()));
      for (final by in const [0, 25, -25, 50, -50]) {
        final at = middle + by * rate;
        if (at >= 0 && at + piece <= all.length) places.add(at);
      }
      if (places.isEmpty) places.add(0);
      for (final at in places) {
        final l = await lineUp(Int16List.sublistView(all, at, min(all.length, at + piece)), from + at / rate, _print!, _printStart, hint: speed);
        if (over || moved) return;
        if (l == null) continue;
        final off = l.his(ours) - line.his(ours);
        _misses = 0;
        // A hundredth here or there is not worth a jump.
        if (!line.sure || off.abs() > .06 || l.tempo != line.tempo) line = l;
        notifyListeners();
        return;
      }
      _guess(show!.about.seconds, seconds, speed ?? 1);
      _missed();
    } finally {
      _aligning = false;
    }
  }

  int _guesses = 0;

  /// Nothing alike around here. A copy much longer than the other mostly has something before the film,
  /// so that is looked at once, and left again when it was not so.
  void _guess(double his, double ours, double tempo) {
    if (line.sure || his <= 0) return;
    final more = his - ours * tempo;
    if (more.abs() < 30 || more.abs() > 600 || ++_guesses > 2) return;
    line = Lineup(tempo: tempo, shift: _guesses == 1 ? more : 0);
    notifyListeners();
  }

  void _missed() {
    if (over || moved || line.sure || ++_misses != 5) return;
    // Different languages, most likely.
    _word = 'ما كدرنا نقارن نسختك بنسخة ${host.name}. إذا أكو فرق، عدّله من زر الضبط';
    notifyListeners();
  }

  bool get sure => line.sure;

  /// What a choice is remembered under: the film's number, which every host gives, or its name.
  String _choice(ShowAbout a) => 'street_same:${app.source}:${a.kind.name}/${a.tmdbId ?? a.key}';

  /// The viewer chose which of his titles the host's film is. It is not asked again.
  void remember(Title t) => app.store.setSetting(_choice(show!.about), t.key);

  /// The host's film among this subscription's titles, whatever it is called there. Null when it can't be told, with [maybe] filled.
  Future<Title?> find(ShowAbout a) async {
    final src = app.source;
    if (!choose) {
      if (app.store.setting(_choice(a)) case final key?) {
        if (app.byKey(key) case final t?) return t;
      }
      // The film's number, when this subscription's titles are known by theirs.
      if (a.tmdbId case final id?) {
        if (app.census.titlesOf(a.kind, id).firstOrNull case final t?) return t;
      }
      final t = app.byKey(a.key) ?? app.inSource(a.wanted);
      if (t.available) return t;
    }
    maybe = const [];
    final db = app.tmdb;
    final id = a.tmdbId ?? await db?.find(a.wanted);
    if (id != null && a.tmdbId == null && !choose) {
      if (app.census.titlesOf(a.kind, id).firstOrNull case final t?) return t;
    }
    final names = [a.name, a.copy, if (db != null && id != null) ...await db.names(a.kind, id)];
    if (over || app.client == null || app.source != src) return null;
    // Hidden categories too: the friend's film may well stand in one.
    final seen = <String>{};
    final all = [for (final t in app.store.titles(src, a.kind)) if (seen.add(t.key)) t];
    if (id != null && !choose) {
      if (all.where((t) => t.tmdbId == id).firstOrNull case final t?) return t;
    }
    final hits = await lookUpAway([for (final t in all) (t.rawName.isEmpty ? t.name : t.rawName, t.year)], names, a.year, a.kind);
    if (over || app.client == null || app.source != src) return null;
    final top = hits.take(12).toList();
    maybe = [for (final h in top) all[h.at]];
    if (choose) return null;
    // The very name, and no year against it.
    final same = top.where((h) => h.like == Likeness.same && h.year != false).toList();
    final sure = same.where((h) => h.year == true).toList();
    if (sure.length == 1) return all[sure.first.at];
    if (same.length == 1) return all[same.first.at];

    // Otherwise something else has to agree: the film's number, or its length.
    final look = top.take(8).toList();
    final about = await Future.wait([for (final h in look) app.details(all[h.at]).then<Details?>((d) => d, onError: (_) => null)]);
    if (over) return null;
    final open = <int>[];
    for (var i = 0; i < look.length; i++) {
      final theirs = about[i]?.tmdbId;
      if (id != null && theirs == id) return all[look[i].at];
      if (id == null || theirs == null) open.add(i);
    }
    bool fits(int i) {
      final h = look[i], minutes = about[i]?.minutes ?? 0;
      if (h.year == false) return false;
      if (a.kind == TitleKind.series) return h.like == Likeness.maybe ? _sameYear(all[h.at], a) : h.year != false;
      final close = minutes > 0 && a.seconds > 0 && (minutes * 60 - a.seconds).abs() < max(180, a.seconds * .06);
      return h.like == Likeness.maybe ? close && h.year == true : close || (h.year == true && minutes == 0);
    }

    for (final like in const [Likeness.same, Likeness.likely, Likeness.maybe]) {
      final good = open.where((i) => look[i].like == like && fits(i)).toList();
      if (good.length == 1) return all[look[good.first].at];
      if (good.isNotEmpty) return null;
    }
    return null;
  }

  static bool _sameYear(Title t, ShowAbout a) => t.year != null && t.year == a.year;

  /// This subscription's copies of the film or the episode, the preferred one first.
  Future<List<({Title title, List<Episode> episodes, int index})>> _copies(ShowAbout a) async {
    if (app.client == null) return const [];
    final t = await find(a);
    if (t == null || app.client == null) return const [];
    maybe = null;
    final best = app.bestVersion(t), quality = qualityOf(a.copy);
    // The host's very copy first, then one of its quality, then the preferred one.
    int rank(Title v) => a.copy.isNotEmpty && v.rawName == a.copy ? 0 : v.id == best.id ? 2 : a.copy.isNotEmpty && qualityOf(v.rawName) == quality ? 1 : 3;
    final all = [...app.versions(t)]..sort((x, y) => rank(x).compareTo(rank(y)));
    if (a.kind == TitleKind.movie) return [for (final v in all) (title: v, episodes: const <Episode>[], index: 0)];
    final out = <({Title title, List<Episode> episodes, int index})>[];
    // A series may stand in parts, each under a name of its own.
    final parts = a.tmdbId == null ? const <Title>[] : [for (final o in app.census.titlesOf(a.kind, a.tmdbId!)) if (o.key != t.key) app.bestVersion(o)];
    for (final v in [...all.take(4), ...parts.take(4)]) {
      final list = (await app.details(v)).episodes;
      final i = episodeAt(list, a.season, a.episode, a.nth);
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
