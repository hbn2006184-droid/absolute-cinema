import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show max, min;

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/theme.dart';
import '../data/finder.dart' show placeOfEpisode;
import '../data/models.dart';
import '../data/xtream_client.dart';
import '../state/app_state.dart';
import '../state/census.dart';
import '../state/prefs.dart';
import '../state/arrivals.dart';
import '../state/street.dart';
import '../state/tuning.dart';
import '../state/tuning.dart' as tuning show aheadOf, placeOf;
import '../sync/hear.dart';
import '../sync/hosting.dart';
import '../sync/lineup.dart';
import '../sync/openings.dart';
import '../sync/tap.dart';
import '../sync/visit.dart';
import 'first_run.dart' show Avatar;
import 'hall.dart';
import 'logo.dart';
import 'phone.dart';
import 'open.dart' show openPersonInstead, openTitleInstead;
import 'player_host.dart';
import 'player_panels.dart';
import 'ticket.dart' show Curtain, stillRoute;
import 'vod_chrome.dart';
import 'widgets.dart' show Btn, Tone, say;
import '../core/place.dart';

/// Movies and episodes: remembers the place, retries, and moves on to the next episode.
class VodPlayerPage extends StatefulWidget {
  const VodPlayerPage(
      {super.key,
      required this.state,
      required this.title,
      required this.episodes,
      required this.index,
      this.fromStart = false,
      this.visit,
      this.curtain});
  final AppState state;
  final Title title;

  /// Empty for a movie.
  final List<Episode> episodes;
  final int index;
  final bool fromStart;

  /// Set for a guest in a friend's hall: only the friend stops, starts and moves the film.
  final Visit? visit;

  /// Something in front of the page: the film gets ready behind it and starts when it is gone.
  final Curtain? curtain;
  @override
  State<VodPlayerPage> createState() => _VodPlayerPageState();
}

class _VodPlayerPageState extends State<VodPlayerPage> with PlayerHost<VodPlayerPage> {
  @override
  final Player player = Player(configuration: const PlayerConfiguration(bufferSize: 96 * 1024 * 1024));
  late final VideoController _video = VideoController(player);
  late final List<StreamSubscription<Object?>> _subs;
  late final Timer _tick;
  late Title _title = widget.title;
  late int _index = widget.index;

  Duration _position = Duration.zero, _duration = Duration.zero;
  DateTime _movedAt = DateTime.now();
  DateTime? _errorAt;
  bool _started = false, _failed = false, _closed = false;
  int _retries = 0, _openId = 0, _savedAt = 0;
  int? _nextIn;
  double _speed = 1;
  int _seconds = 0;
  int? _tmdbId;
  Details? _details;
  List<Person> _people = const [];
  List<Title> _similar = const [];
  List<(Duration, Duration)> _intros = const [];

  /// The opening found by its sound, and the place a viewer left by skipping it.
  OpeningWatch? _opening;
  Duration? _skipped;
  Timer? _skipOff;

  @override
  AppState get app => widget.state;
  @override
  String? get delayKey => _title.key;
  @override
  ({String name, int? tmdbId, int? season, int? episode})? get wanted =>
      (name: _title.name, tmdbId: _tmdbId ?? _title.tmdbId, season: _episode?.season, episode: _episode?.number);

  Episode? get _episode => widget.episodes.isEmpty ? null : widget.episodes[_index];
  bool get _hasNext => _index + 1 < widget.episodes.length;
  String get _itemId => _episode?.id ?? _title.id;

  void _redraw(Object? _) {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    Census.players++;
    _subs = [
      // Player error text can contain the stream address, so it is never shown or logged.
      player.stream.error.listen((_) {
        _errorAt ??= DateTime.now();
        widget.curtain?.filmReady();
      }),
      player.stream.duration.listen((d) {
        if (d > Duration.zero && mounted) setState(() => _duration = d);
      }),
      player.stream.buffering.listen((b) {
        // A short hiccup is nobody's business; a real wait is told to the guests.
        _waiting?.cancel();
        if (!b && !_stuck) return;
        _waiting = Timer(Duration(milliseconds: b ? 900 : 0), () {
          _stuck = b && player.state.playing;
          _hosting?.tell();
        });
      }),
      player.stream.position.listen(_moved),
      player.stream.playing.listen((v) {
        _hosting?.tell();
        _redraw(v);
      }),
      player.stream.tracks.listen(_redraw),
      player.stream.track.listen(_redraw),
      player.stream.completed.listen((done) {
        if (done && _started) _ended();
      }),
    ];
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    if (widget.visit case final v?) {
      v.addListener(_visited);
      _seats = v.seats;
      _door.start(_others(_seats));
      _pace = Timer.periodic(const Duration(milliseconds: 500), (_) => unawaited(_follow()));
      unawaited(_open(_beside()));
    } else {
      unawaited(_open(widget.fromStart ? Duration.zero : _savedPlace()));
      if (app.street.can) {
        _hosting = Hosting(app.street, now: _shown, onSeats: _came, onAsked: _hearMine)..start();
      }
    }
    unawaited(_learn());
    enterHost(after: widget.curtain?.whenGone);
    wake();
  }

  /// What the panels show.
  Future<void> _learn() async {
    final d = await app.details(_title);
    if (!mounted) return;
    setState(() {
      _details = d;
      _tmdbId = d.tmdbId;
      _people = [...d.crew, ...d.cast.where((c) => !d.crew.any((m) => m.name == c.name))];
      _similar = app.similarTo(_title, d);
    });
  }

  Duration _savedPlace() {
    final p = app.placeFor(_title, _episode);
    return p != null && p.resumable ? Duration(seconds: p.position - 3) : Duration.zero;
  }

  @override
  void dispose() {
    _closed = true;
    Census.players--;
    app.presence.stop();
    widget.curtain?.filmReady();
    _save();
    _tick.cancel();
    _pace?.cancel();
    _waiting?.cancel();
    _rowOff?.cancel();
    _saidOff?.cancel();
    _newsOff?.cancel();
    _door.close();
    unawaited(_hosting?.close());
    widget.visit
      ?..removeListener(_visited)
      ..dispose();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    disposeHost();
    _opening?.over = true;
    _skipOff?.cancel();
    unawaited(player.dispose().whenComplete(() => _tap?.close()));
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.state.reloadPersonal());
    super.dispose();
  }

  // Together with friends

  bool get _guest => widget.visit != null;
  Hosting? _hosting;
  final _follower = Follower();
  Timer? _pace, _rowOff;
  List<Viewer> _seats = const [];
  bool _row = false, _leaving = false;
  double _rate = 1, _alignAt = 0;
  Timer? _waiting;
  bool _stuck = false;

  /// Said over the film for a moment.
  String _said = '';

  Viewer get _me => Viewer(
      id: app.cloud.email, name: app.profileName.isEmpty ? 'أنت' : app.profileName, avatar: app.avatar);

  /// Everyone in the hall, the one who chose the film first.
  List<Viewer> get _hall => [if (_guest) widget.visit!.host else _me, ..._seats.where((v) => v.ready)];

  /// The seats, for a moment, when the viewer asks who is here.
  void _showRow() {
    _rowOff?.cancel();
    _rowOff = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _row = false);
    });
    setState(() {
      controls = false;
      _row = true;
    });
  }

  void _tell(String words) {
    _saidOff?.cancel();
    _saidOff = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _said = '');
    });
    setState(() => _said = words);
  }

  /// The viewer needs no telling that he came in himself.
  List<Viewer> _others(List<Viewer> l) => [for (final v in l) if (v.id != app.cloud.user) v];

  Timer? _saidOff, _newsOff;
  late final _door = Arrivals((words) {
    if (!mounted || !app.prefs.on(Flag.arrivals)) return;
    _newsOff?.cancel();
    _newsOff = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _news = '');
    });
    setState(() => _news = words);
  });

  /// One small line about who came in. Nothing moves over the film.
  String _news = '';

  /// For the street: what plays here at this moment.
  Future<({String item, ShowAbout about, double pos, bool playing})?> _shown() async {
    if (!mounted || !_started || _duration == Duration.zero) return null;
    final e = _episode;
    final pos = await tuning.placeOf(player) ?? _position.inMilliseconds / 1000;
    return (
      item: '${_title.key}/${e?.season ?? 0}/${e?.number ?? 0}/${_title.id.hashCode}',
      about: ShowAbout(
          kind: _title.kind,
          key: _title.key,
          name: _title.name,
          year: _title.year,
          tmdbId: app.census.idOf(_title) ?? _tmdbId ?? _title.tmdbId,
          season: e?.season ?? 0,
          episode: e?.number ?? 0,
          nth: placeOfEpisode(widget.episodes, e),
          seconds: _duration.inMilliseconds / 1000,
          rate: _speed,
          copy: _title.rawName,
          waits: _stuck),
      pos: pos,
      playing: player.state.playing && !_stuck,
    );
  }

  void _came(List<Viewer> seats) {
    if (!mounted) return;
    setState(() => _seats = seats);
    _door.now(_others(seats));
  }

  /// What passes to the player is kept for a while, so that friends' copies can be compared without asking the source again.
  Tap? _tap;
  double _since = 0;
  bool get _shared => _guest || _listens || (app.street.can && app.street.hasFriends);

  /// A series on a computer: openings are looked for by their sound.
  bool get _listens => (_episode?.number ?? 0) > 0 && !_guest && Platform.isWindows && app.prefs.on(Flag.skipButton);

  /// The sound around this moment, for a guest. The film knows nothing of it.
  Future<(double, Heard)?> _hearMine() async {
    final here = await tuning.placeOf(player), ahead = await tuning.aheadOf(player) ?? 0;
    return here == null || ahead < 12 ? null : _hearBetween(here - 75, here + min(ahead - 2, 45));
  }

  Future<(double, Heard)?> _hearBetween(double from, double to) async {
    final tap = _tap, id = _openId;
    if (tap == null || !_started || _closed) return null;
    final a = max(from, _since + 1);
    if (to - a < 12) return null;
    final h = await hearKept(tap, a, to);
    return _closed || id != _openId ? null : h;
  }

  /// Where a guest's film should open.
  Duration _beside() => Duration(milliseconds: (max(0, (widget.visit?.target ?? 0) + (widget.visit?.show?.playing == true ? 1.5 : 0)) * 1000).round());

  void _visited() {
    final v = widget.visit;
    if (v == null || !mounted || _leaving) return;
    if (v.closed) {
      _leaving = true;
      say(context, '${v.host.name} طلع من الفلم');
      unawaited(Navigator.of(context).maybePop());
      return;
    }
    if (v.moved) {
      // Another film or episode there: in through the door again.
      _leaving = true;
      unawaited(Navigator.of(context).pushReplacement(stillRoute(HallDoorPage(host: v.host))));
      return;
    }
    if (v.takeWord() case final w?) _tell(w);
    if (v.seats.length != _seats.length || v.seats.any((x) => !_seats.contains(x))) {
      _seats = v.seats;
      _door.now(_others(_seats));
    }
    setState(() {});
  }

  /// The guest says this is not what the host watches: back to the door, to choose it.
  void _another() {
    if (_leaving) return;
    _leaving = true;
    unawaited(Navigator.of(context).pushReplacement(stillRoute(HallDoorPage(host: widget.visit!.host, choose: true))));
  }

  /// Keeps this film at the host's moment.
  Future<void> _follow() async {
    final v = widget.visit;
    if (v == null || !_started || _failed || (widget.curtain != null && !widget.curtain!.gone) || player.state.buffering) return;
    final show = v.show;
    if (show == null) return;
    final here = await tuning.placeOf(player), target = v.target;
    if (here == null || target == null || !mounted) return;
    v.seated();
    final ahead = await tuning.aheadOf(player) ?? 0, clock = ServerClock.here();
    if (!mounted) return;
    if (_duration > Duration.zero && show.playing && ahead > 14 && clock > _alignAt) {
      // Soon again while nothing was found, then every few minutes.
      _alignAt = clock + 60;
      unawaited(v.align(_duration.inMilliseconds / 1000, here, ahead, _hearBetween)
          .whenComplete(() => _alignAt = ServerClock.here() + (v.sure ? 240 : 5)));
    }
    final step =
        _follower.next(ours: here, target: target, playing: show.playing, base: show.about.rate / v.line.tempo, now: clock, ahead: ahead);
    final runs = show.playing && !step.hold;
    if (runs != player.state.playing) unawaited(runs ? player.play() : player.pause());
    if (step.seek case final to? when _duration == Duration.zero || to < _duration.inSeconds - 1) {
      _movedAt = DateTime.now();
      if (step.far) {
        _since = to;
        // The parts loaded from there on are compared anew.
        if ((to - here).abs() > 60) _alignAt = min(_alignAt, clock + 10);
      }
      unawaited(player.seek(Duration(milliseconds: (to * 1000).round())));
    }
    if ((step.rate - _rate).abs() > .002) {
      _rate = step.rate;
      unawaited(player.setRate(_rate));
    }
  }

  Future<void> _open(Duration at) async {
    final id = ++_openId;
    _started = false;
    _failed = false;
    why = null;
    _intros = const [];
    _opening?.over = true;
    _opening = null;
    _skipped = null;
    _errorAt = null;
    _nextIn = null;
    _position = at;
    _savedAt = at.inSeconds;
    _movedAt = DateTime.now();
    _redraw(null);
    final client = widget.state.client;
    if (client == null) return;
    final e = _episode;
    final url = e == null ? client.movieUrl(_title) : client.episodeUrl(e);
    try {
      await preferLanguages(player, app.prefs);
      if (_closed || id != _openId) return;
      final waits = widget.curtain != null && !widget.curtain!.gone;
      // A film opened paused does not say when it is ready. So it starts without a sound, and stops at its first picture.
      final loud = player.state.volume;
      if (waits) await player.setVolume(0);
      _tap?.close();
      _tap = null;
      _since = at.inMilliseconds / 1000;
      // Straight from the source when anything went wrong before.
      if (_shared && _retries == 0) {
        _tap = await Tap.open(url, agent: XtreamClient.userAgent, folder: '${(await Place.temp()).path}/absolute_cinema_tap');
        if (_closed || id != _openId) return _tap?.close();
        if (_listens && _tap != null) _opening = OpeningWatch(app.store, _title.key, e!.season, e.number, _hearBetween);
      }
      await player.open(Media('${_tap?.film ?? url}', start: at, httpHeaders: const {'User-Agent': XtreamClient.userAgent}));
      if (waits) {
        await widget.curtain!.whenGone;
        if (_closed || id != _openId) return;
        _movedAt = DateTime.now();
        await player.setVolume(loud);
        await player.play();
      }
      if (_closed || id != _openId) return;
      await player.setRate(_guest ? _rate : _speed);
      await loadDelays();
      if (app.prefs.get(Pick.subLang) == 'off') await player.setSubtitleTrack(SubtitleTrack.no());
    } catch (_) {
      _errorAt ??= DateTime.now();
    }
  }

  void _moved(Duration p) {
    // Zero is what a newly opened file reports before it plays.
    if (!mounted || p == Duration.zero || p == _position) return;
    if (!_started) unawaited(_findIntros());
    if (widget.curtain case final c? when !c.gone && !_started) {
      unawaited(player.pause());
      c.filmReady();
    }
    setState(() {
      _position = p;
      _started = true;
    });
    if (app.prefs.on(Flag.autoSkip) && !_guest) {
      // Only where the file says so; what was found by its sound waits for the viewer.
      if (_playingNow(_intros) case final i?) _seek(i.$2);
    }
    _movedAt = DateTime.now();
    _errorAt = null;
    if ((p.inSeconds - _savedAt).abs() >= 10) {
      _savedAt = p.inSeconds;
      _retries = 0;
      _save();
    }
  }

  Future<void> _findIntros() async {
    final id = _openId;
    final found = await introsIn(player);
    if (mounted && id == _openId) setState(() => _intros = found);
  }

  Future<void> _lookForOpening() async {
    final w = _opening;
    if (w == null || w.over || !_started || _stuck || player.state.buffering) return;
    final here = await tuning.placeOf(player), ahead = await tuning.aheadOf(player) ?? 0;
    if (here == null || here > OpeningWatch.reach || _closed || !identical(w, _opening)) return;
    if (await w.look(_since + 1, here + ahead - 2) && mounted && identical(w, _opening)) setState(() {});
  }

  /// What the file itself marks goes first: it knows better.
  (Duration, Duration)? _playingNow(Iterable<(Duration, Duration)> of) =>
      of.where((i) => _position >= i.$1 && _position < i.$2 - const Duration(seconds: 2)).firstOrNull;
  (Duration, Duration)? get _intro => _playingNow(_intros) ?? (_intros.isEmpty ? _playingNow([if (_opening?.found case final f?) f]) : null);

  void _skip((Duration, Duration) i) {
    final from = _position;
    _seek(i.$2);
    _skipOff?.cancel();
    setState(() => _skipped = from);
    _skipOff = Timer(const Duration(seconds: 8), () {
      if (mounted) setState(() => _skipped = null);
    });
  }

  void _save() {
    if (_seconds > 0) {
      app.logWatching(_title.kind, app.about(_title), _seconds);
      _seconds = 0;
    }
    if (!_started || _duration.inSeconds < 60) return;
    final e = _episode;
    final pos = _position.inSeconds, dur = _duration.inSeconds;
    widget.state.saveProgress(
      Progress(
        kind: _title.kind,
        itemId: _itemId,
        titleKey: _title.key,
        titleId: _title.id,
        season: e?.season ?? 0,
        episode: e?.number ?? 0,
        position: pos,
        duration: dur,
        done: pos >= dur * .9,
        at: DateTime.now().microsecondsSinceEpoch),
      title: _title,
      episodes: widget.episodes,
    );
  }

  /// For Discord: what plays, while it plays.
  void _present() {
    if (!_started || _failed || !player.state.playing || _duration == Duration.zero) return app.presence.stop();
    app.presence.watching(_title,
        episode: _episode, pos: _position.inMilliseconds / 1000, seconds: _duration.inMilliseconds / 1000, speed: _speed, poster: _details?.poster ?? '');
  }

  void _check() {
    if (!mounted) return;
    _present();
    if (_failed) return;
    if (widget.curtain case final c? when !c.gone) {
      _movedAt = DateTime.now();
      return;
    }
    if (_started && player.state.playing) _seconds++;
    if (_opening != null && _seconds % 3 == 0) unawaited(_lookForOpening());
    if (_nextIn case final n?) {
      if (n == 0) return; // Waits for the viewer.
      n <= 1 ? _playAt(_index + 1) : setState(() => _nextIn = n - 1);
      return;
    }
    if (_started && !player.state.playing) {
      _movedAt = DateTime.now(); // Paused by the viewer.
      return;
    }
    final still = DateTime.now().difference(_movedAt);
    if (still > Duration(seconds: _guest ? 20 : 30) || (_errorAt != null && still > const Duration(seconds: 6))) _trouble();
  }

  void _trouble() {
    if (_retries < 2) {
      _retries++;
      unawaited(_open(_guest ? _beside() : _position));
      return;
    }
    // Another copy of the same movie, when the source has one.
    if (_episode == null && !_guest && app.prefs.on(Flag.failover)) {
      final all = widget.state.versions(_title);
      final at = all.indexWhere((v) => v.id == _title.id);
      if (at >= 0 && at + 1 < all.length) {
        _title = all[at + 1];
        _retries = 1;
        unawaited(_open(_position));
        return;
      }
    }
    _openId++;
    unawaited(player.stop());
    setState(() => _failed = true);
    unawaited(askWhy());
  }

  void _ended() {
    // A cut connection also reports the end, long before the real one.
    if (_duration > Duration.zero && _position < _duration * .97) return _trouble();
    _save();
    panel = null;
    if (_guest) return; // The host decides what comes next.
    if (_hasNext) {
      setState(() => _nextIn = app.prefs.on(Flag.autoNext) ? 8 : 0);
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  void _playAt(int i) {
    _save();
    _index = i;
    _duration = Duration.zero;
    _retries = 0;
    unawaited(_open(_savedPlace()));
    wake();
  }

  /// [quiet] leaves the controls as they are.
  void _seek(Duration to, {bool quiet = false}) {
    final end = _duration - const Duration(seconds: 2);
    final at = to < Duration.zero ? Duration.zero : (end > Duration.zero && to > end ? end : to);
    _movedAt = DateTime.now();
    // Two jumps in a row count from the first one's place.
    if (_started) setState(() => _position = at);
    if ((at.inMilliseconds / 1000 - _since).abs() > 1) _since = at.inMilliseconds / 1000;
    unawaited(player.seek(at).then((_) => _hosting?.tell()));
    if (!quiet) wake();
  }

  /// The host has stopped the film, and is not only waiting for it to load.
  bool get _stopped {
    final s = widget.visit?.show;
    return s != null && _started && !s.playing && !s.about.waits;
  }

  void _hostOnly() => _tell('${widget.visit!.host.name} يتحكم بالفلم');

  KeyEventResult _panelKey(String p) {
    togglePanel(p);
    return KeyEventResult.handled;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Letters go by their place on the keyboard, so they work while it is set to Arabic.
    final place = e.physicalKey;
    if (_guest && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.space ||
        place == PhysicalKeyboardKey.keyN || place == PhysicalKeyboardKey.keyL)) {
      if (e is KeyDownEvent) _hostOnly();
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seek(_position - const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seek(_position + const Duration(seconds: 10));
    } else if (k == LogicalKeyboardKey.arrowUp) {
      volume(5);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      volume(-5);
    } else if (e is KeyRepeatEvent) {
      return KeyEventResult.ignored;
    } else if (k == LogicalKeyboardKey.space) {
      unawaited(player.playOrPause());
    } else if (place == PhysicalKeyboardKey.keyF) {
      unawaited(toggleFull());
    } else if (place == PhysicalKeyboardKey.keyM) {
      mute();
    } else if (place == PhysicalKeyboardKey.keyN && _hasNext) {
      _playAt(_index + 1);
    } else if (place == PhysicalKeyboardKey.keyL && widget.episodes.isNotEmpty) {
      return _panelKey('episodes');
    } else if (k == LogicalKeyboardKey.escape) {
      escape();
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }
    wake();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final e = _episode;
    // On a computer a pause keeps the controls up; on a phone a tap decides.
    final show = controls || panel != null || (!Phone.of(context) && !_guest && _started && !player.state.playing);
    return stage(
      video: _video,
      onKey: _key,
      onTap: () {
        if (!_guest) unawaited(player.playOrPause());
        wake();
      },
      shown: show || _failed,
      onJump: _guest ? null : (by) => _seek(_position + Duration(seconds: by), quiet: true),
      layers: [
        if (_stopped) IgnorePointer(child: HallLights(who: _hall)),
        if (_seats.isNotEmpty && !_stopped)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedSlide(
                offset: Offset(0, (_row || (_guest && !_started && !_failed)) && !show ? 0 : 1),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                child: HallRow(who: _hall, height: Phone.of(context) ? 104 : 170),
              ),
            ),
          ),
        PositionedDirectional(
          top: Phone.of(context) ? 16 : 24,
          end: Phone.of(context) ? 16 : 28,
          child: IgnorePointer(
            child: AnimatedOpacity(
                opacity: _news.isEmpty || show ? 0 : 1, duration: const Duration(milliseconds: 250), child: _news.isEmpty ? const SizedBox.shrink() : ArrivalLine(_news)),
          ),
        ),
        if (_said.isNotEmpty)
          Positioned(top: Phone.of(context) ? 62 : 96, left: 0, right: 0, child: IgnorePointer(child: Center(child: _Said(_said)))),
        if (!_guest && app.prefs.on(Flag.skipButton) && panel == null && _nextIn == null)
          if (_skipped case final back?)
            PositionedDirectional(
                end: 32,
                bottom: _above(show),
                child: Btn('رجّعني', () {
                  _seek(back);
                  setState(() => _skipped = null);
                }, icon: Icons.undo_rounded, tone: Tone.quiet))
          else if (_intro case final i?)
            PositionedDirectional(
                end: 32, bottom: _above(show), child: Btn('تخطي المقدمة', () => _skip(i), icon: Icons.fast_forward_rounded)),
        if (!_started && !_failed) const IgnorePointer(child: Center(child: Loading(width: 80))),
        if (_guest && _started && !_failed && !_stopped && player.state.buffering)
          IgnorePointer(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Loading(width: 80),
                const SizedBox(height: 14),
                _Said('دنلحگ ${widget.visit!.host.name}'),
              ]),
            ),
          ),
        if (show || _failed)
          ExcludeFocus(
            child: PlayerChrome(
              name: PlayingName(
                  name: _title.name,
                  logo: _details?.logo ?? '',
                  under: e == null ? '' : 'الموسم ${e.season}، الحلقة ${e.number}${e.title.isEmpty ? '' : '  |  ${e.title}'}'),
              badge: badge,
              onBack: () => unawaited(Navigator.of(context).maybePop()),
              corner: [if (_guest || _seats.isNotEmpty) ..._company()],
              centre: !_started || _failed || _guest ? const [] : _centre(),
              tools: _tools(),
              bar: _guest
                  ? SeekBar(position: _position, duration: _duration, onSeek: (_, {bool quiet = false}) => _hostOnly())
                  : SeekBar(position: _position, duration: _duration, onSeek: _seek),
              tabs: _tabs(),
              panel: _panel(),
            ),
          ),
        if (_failed)
          failure('ما كدرنا نشغله هسه', () {
            _retries = 0;
            unawaited(_open(_position));
          }),
        if (_nextIn case final n?)
          PositionedDirectional(
            end: 32,
            bottom: _above(show),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: const Color(0xF217171A), borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(n == 0 ? 'خلصت الحلقة' : 'الحلقة التالية بعد $n'),
                const SizedBox(width: 16),
                Btn(n == 0 ? 'الحلقة التالية' : 'شغّلها', () => _playAt(_index + 1)),
                const SizedBox(width: 8),
                TextButton(
                    onPressed: () {
                      setState(() => _nextIn = null);
                      unawaited(Navigator.of(context).maybePop());
                    },
                    child: const Text('لا، اطلع')),
              ]),
            ),
          ),
      ],
    );
  }

  /// Room for something that stands over the bar, or low when the bar is away.
  double _above(bool shown) => Phone.of(context) ? (shown ? 150 : 40) : (shown ? 250 : 60);

  List<Widget> _centre() {
    final phone = Phone.of(context);
    void jump(int by) => _seek(_position + Duration(seconds: by));
    return [
      BarIcon.soft(Icons.replay_10_rounded, '10 ثواني لورا', () => jump(-10), size: phone ? 50 : 58),
      playButton(phone ? 62 : 72),
      BarIcon.soft(Icons.forward_10_rounded, '10 ثواني لقدام', () => jump(10), size: phone ? 50 : 58),
    ];
  }

  /// Who else is in the hall.
  List<Widget> _company() => [
        InkWell(
          borderRadius: BorderRadius.circular(23),
          onTap: _showRow,
          child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: C.glass, borderRadius: BorderRadius.circular(23)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, v) in _hall.take(3).indexed) ...[if (i > 0) const SizedBox(width: 4), Avatar(v.avatar, size: 28)],
            const SizedBox(width: 10),
            Text(_guest ? 'سينما ${widget.visit!.host.name}' : '${_hall.length} بالصالة',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ]),
        )),
        const SizedBox(width: 10),
      ];

  List<Title> get _versions => _episode == null ? app.versions(_title) : const [];

  List<PlayerTab> _tabs() {
    PlayerTab tab(String label, String name) => PlayerTab(label, () => togglePanel(name), on: panel == name);
    return [
      tab('معلومات', 'info'),
      if (!_guest) ...[
      if (widget.episodes.length > 1) tab('الحلقات', 'episodes'),
      if (_hasNext) PlayerTab('الحلقة التالية', () => _playAt(_index + 1), icon: Icons.skip_next_rounded),
      if (_people.isNotEmpty) tab('الممثلين', 'people'),
      if (_similar.isNotEmpty) tab('مشابه', 'similar'),
      if (_versions.length > 1) tab('النسخة', 'versions'),
      ],
    ];
  }

  Widget? _panel() => switch (panel) {
        'info' => InfoPanel(title: _title, details: _details, episode: _episode),
        'episodes' => EpisodesPanel(
            title: _title,
            episodes: widget.episodes,
            now: _index,
            picture: _details?.backdrop ?? '',
            onPick: (i) {
              panel = null;
              _playAt(i);
            }),
        // These leave the film, which keeps its place, so that only one stream is ever open.
        'people' => PeoplePanel(people: _people, onPick: (p) => openPersonInstead(context, p)),
        'similar' => SimilarPanel(titles: _similar, onPick: (t) => openTitleInstead(context, t)),
        'versions' => ChoicePanel(
            options: [for (final v in _versions) v.rawName],
            now: _versions.indexWhere((v) => v.id == _title.id),
            onPick: (i) {
              _title = _versions[i];
              _retries = 0;
              panel = null;
              unawaited(_open(_position));
              wake();
            }),
        _ => null,
      };

  List<Widget> _tools() {
    return [
      ...trackTools(alwaysSubtitles: true),
      if (_guest)
        menu<double>(
            Icons.tune_rounded,
            'ضبط الفرق وي ${widget.visit!.host.name}',
            () => [
                  for (final (v, t) in const [(10.0, 'قدّمه 10 ثواني'), (1.0, 'قدّمه ثانية'), (.25, 'قدّمه ربع ثانية'), (-.25, 'رجّعه ربع ثانية'), (-1.0, 'رجّعه ثانية'), (-10.0, 'رجّعه 10 ثواني')])
                    PopupMenuItem(value: v, child: Text(t)),
                  const PopupMenuItem(value: double.infinity, child: Text('مو نفس الفلم؟ اختار غيره')),
                ],
            (v) => v.isFinite ? widget.visit!.nudge(v) : _another())
      else
      menu<double>(
          Icons.speed_rounded,
          'السرعة',
          text: _speed == 1 ? null : '${_speed}x',
          () => [
                for (final v in const [.5, .75, 1.0, 1.25, 1.5, 2.0])
                  CheckedPopupMenuItem(value: v, checked: v == _speed, child: Text('${v}x')),
              ], (v) {
        setState(() => _speed = v);
        unawaited(player.setRate(v).then((_) => _hosting?.tell()));
      }),
      sizeTool(),
      ...windowTools(),
    ];
  }
}

/// A few words over the film.
/// A small quiet line in the corner of the film.
class ArrivalLine extends StatelessWidget {
  const ArrivalLine(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(18)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.chair_rounded, size: 16, color: C.muted),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 14, color: Color(0xFFE4E1DA))),
        ]),
      );
}

class _Said extends StatelessWidget {
  const _Said(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(color: const Color(0xE617171A), borderRadius: BorderRadius.circular(26)),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.5)),
      );
}
