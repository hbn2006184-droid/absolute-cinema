import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/xtream_client.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import '../state/street.dart';
import '../state/tuning.dart';
import '../state/tuning.dart' as tuning show placeOf;
import '../sync/hear.dart';
import '../sync/hosting.dart';
import '../sync/lineup.dart';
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
import 'widgets.dart' show Btn, say;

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
    _subs = [
      // Player error text can contain the stream address, so it is never shown or logged.
      player.stream.error.listen((_) {
        _errorAt ??= DateTime.now();
        widget.curtain?.filmReady();
      }),
      player.stream.duration.listen((d) {
        if (d > Duration.zero && mounted) setState(() => _duration = d);
      }),
      player.stream.buffering.listen((_) => _hosting?.tell()),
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
    widget.curtain?.filmReady();
    _save();
    _tick.cancel();
    _pace?.cancel();
    _rowOff?.cancel();
    unawaited(_hosting?.close());
    widget.visit
      ?..removeListener(_visited)
      ..dispose();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    disposeHost();
    unawaited(player.dispose());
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
  double _rate = 1;

  /// Said over the film for a moment.
  String _said = '';

  Viewer get _me => Viewer(
      id: app.cloud.email, name: app.profileName.isEmpty ? 'أنت' : app.profileName, avatar: app.avatar);

  /// Everyone in the hall, the one who chose the film first.
  List<Viewer> get _hall => [if (_guest) widget.visit!.host else _me, ..._seats.where((v) => v.ready)];

  void _showRow([String said = '']) {
    _rowOff?.cancel();
    _rowOff = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _row = false);
      _said = '';
    });
    setState(() {
      _row = true;
      if (said.isNotEmpty) _said = said;
    });
  }

  /// For the street: what plays here at this moment.
  Future<({String item, ShowAbout about, double pos, bool playing})?> _shown() async {
    if (!mounted || (!_started && !_hearing) || _duration == Duration.zero) return null;
    final e = _episode;
    final pos = (_hearing ? null : await tuning.placeOf(player)) ?? _position.inMilliseconds / 1000;
    return (
      item: '${_title.key}/${e?.season ?? 0}/${e?.number ?? 0}/${_title.id.hashCode}',
      about: ShowAbout(
          kind: _title.kind,
          key: _title.key,
          name: _title.name,
          year: _title.year,
          tmdbId: _tmdbId ?? _title.tmdbId,
          season: e?.season ?? 0,
          episode: e?.number ?? 0,
          seconds: _duration.inMilliseconds / 1000,
          rate: _speed,
          waits: _hearing || (player.state.playing && player.state.buffering)),
      pos: pos,
      playing: player.state.playing && !player.state.buffering && !_hearing,
    );
  }

  void _came(List<Viewer> seats) {
    if (!mounted) return;
    final fresh = seats.where((v) => !_seats.any((o) => o.id == v.id)).firstOrNull;
    final gone = _seats.where((o) => !seats.any((v) => v.id == o.id)).firstOrNull;
    _seats = seats;
    _showRow(fresh != null && !fresh.ready
        ? '${fresh.name} ديدخل'
        : gone != null
            ? '${gone.name} طلع'
            : '');
  }

  /// A guest needs a minute of this copy's sound. With one connection to spare the film goes on; otherwise it stops for a moment.
  bool _hearing = false;
  Future<(double, Heard)?> _hearMine() async {
    final client = widget.state.client;
    if (client == null || !_started || _closed) return null;
    final e = _episode, id = _openId;
    final url = e == null ? client.movieUrl(_title) : client.episodeUrl(e);
    final from = max(0, _position.inMilliseconds / 1000 - 25).toDouble();
    final info = await app.checkAccount();
    if (_closed || id != _openId) return null;
    final spare = info == null || info.maxConnections == 0 || info.maxConnections - max(1, info.activeConnections) >= 1;
    if (spare) {
      final h = await hear(url, from, 60);
      return h == null || _closed ? null : (from, h);
    }
    final playing = player.state.playing, at = _position;
    setState(() => _hearing = true);
    _openId++;
    await player.stop();
    // The source needs a moment to see that a connection is gone.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final h = await hear(url, from, 60);
    if (_closed) return null;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    setState(() => _hearing = false);
    await _open(at);
    if (!playing && !_closed) await player.pause();
    return h == null ? null : (from, h);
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
    if (v.seats.length != _seats.length || v.seats.any((x) => !_seats.contains(x))) {
      _seats = v.seats;
      _showRow();
    }
    setState(() {});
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
    if (show.playing != player.state.playing) unawaited(show.playing ? player.play() : player.pause());
    final step = _follower.next(
        ours: here, target: target, playing: show.playing, base: show.about.rate / v.line.tempo, now: ServerClock.here());
    if (step.seek case final to? when _duration == Duration.zero || to < _duration.inSeconds - 1) {
      _movedAt = DateTime.now();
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
      await player.open(Media('$url', start: at, httpHeaders: const {'User-Agent': XtreamClient.userAgent}));
      if (waits) {
        await widget.curtain!.whenGone;
        if (_closed || id != _openId) return;
        _movedAt = DateTime.now();
        await player.setVolume(loud);
        await player.play();
      }
      if (_closed || id != _openId) return;
      await player.setRate(_guest ? _rate : _speed);
      if (_guest && !widget.visit!.line.sure && mounted) _showRow('ضبطناه تقريبي. إذا أكو فرق، عدّله من زر الضبط');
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
      if (_intro case final i?) _seek(i.$2);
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

  /// The intro or recap playing right now.
  (Duration, Duration)? get _intro =>
      _intros.where((i) => _position >= i.$1 && _position < i.$2 - const Duration(seconds: 2)).firstOrNull;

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

  void _check() {
    if (!mounted || _failed) return;
    if (widget.curtain case final c? when !c.gone) {
      _movedAt = DateTime.now();
      return;
    }
    if (_started && player.state.playing) _seconds++;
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
    if (still > const Duration(seconds: 30) || (_errorAt != null && still > const Duration(seconds: 6))) _trouble();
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
    unawaited(player.seek(at).then((_) => _hosting?.tell()));
    if (!quiet) wake();
  }

  /// The host has stopped the film, and is not only waiting for it to load.
  bool get _stopped {
    final s = widget.visit?.show;
    return s != null && _started && !s.playing && !s.about.waits;
  }

  void _hostOnly() => _showRow('${widget.visit!.host.name} يتحكم بالفلم');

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
        if (_hearing) IgnorePointer(child: Center(child: _Said(Icons.meeting_room_rounded, '${_seats.isEmpty ? 'صديقك' : _seats.last.name} ديدخل، لحظة ونكمل'))),
        if (_seats.isNotEmpty && !_stopped)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedSlide(
                offset: Offset(0, _row && !show ? 0 : 1),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                child: HallRow(who: _hall, height: Phone.of(context) ? 104 : 170),
              ),
            ),
          ),
        if (_row && _said.isNotEmpty && !_hearing)
          Positioned(top: Phone.of(context) ? 62 : 96, left: 0, right: 0, child: IgnorePointer(child: Center(child: _Said(null, _said)))),
        if (!_guest && app.prefs.on(Flag.skipButton) && panel == null && _nextIn == null)
          if (_intro case final i?)
            PositionedDirectional(
                end: 32, bottom: _above(show), child: Btn('تخطي المقدمة', () => _seek(i.$2), icon: Icons.fast_forward_rounded)),
        if (!_started && !_failed) const IgnorePointer(child: Center(child: Loading(width: 80))),
        if (show || _failed)
          ExcludeFocus(
            child: PlayerChrome(
              name: PlayingName(
                  name: _title.name,
                  logo: _details?.logo ?? '',
                  under: e == null ? '' : 'الموسم ${e.season}، الحلقة ${e.number}${e.title.isEmpty ? '' : '  |  ${e.title}'}'),
              badge: badge,
              onBack: () => unawaited(Navigator.of(context).maybePop()),
              corner: [if (_guest || _seats.isNotEmpty) ..._company(), ...corner()],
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
        Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: C.glass, borderRadius: BorderRadius.circular(23)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (i, v) in _hall.take(3).indexed) ...[if (i > 0) const SizedBox(width: 4), Avatar(v.avatar, size: 28)],
            const SizedBox(width: 10),
            Text(_guest ? 'سينما ${widget.visit!.host.name}' : '${_hall.length} بالصالة',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ]),
        ),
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
                  for (final (v, t) in const [(2.0, 'قدّمه ثانيتين'), (.25, 'قدّمه ربع ثانية'), (-.25, 'رجّعه ربع ثانية'), (-2.0, 'رجّعه ثانيتين')])
                    PopupMenuItem(value: v, child: Text(t)),
                ],
            (v) => widget.visit!.nudge(v))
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
    ];
  }
}

/// A few words over the film.
class _Said extends StatelessWidget {
  const _Said(this.icon, this.text);
  final IconData? icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(color: const Color(0xE617171A), borderRadius: BorderRadius.circular(26)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 10)],
          Flexible(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.5))),
        ]),
      );
}
