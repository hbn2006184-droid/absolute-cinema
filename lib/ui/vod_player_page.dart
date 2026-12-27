import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/models.dart';
import '../data/xtream_client.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import '../state/tuning.dart';
import 'logo.dart';
import 'phone.dart';
import 'player_host.dart';
import 'vod_chrome.dart';
import 'widgets.dart' show Btn, SeenMark;

/// Movies and episodes: remembers the place, retries, and moves on to the next episode.
class VodPlayerPage extends StatefulWidget {
  const VodPlayerPage(
      {super.key,
      required this.state,
      required this.title,
      required this.episodes,
      required this.index,
      this.fromStart = false});
  final AppState state;
  final Title title;

  /// Empty for a movie.
  final List<Episode> episodes;
  final int index;
  final bool fromStart;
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
      player.stream.error.listen((_) => _errorAt ??= DateTime.now()),
      player.stream.duration.listen((d) {
        if (d > Duration.zero && mounted) setState(() => _duration = d);
      }),
      player.stream.position.listen(_moved),
      player.stream.playing.listen(_redraw),
      player.stream.tracks.listen(_redraw),
      player.stream.track.listen(_redraw),
      player.stream.completed.listen((done) {
        if (done && _started) _ended();
      }),
    ];
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    unawaited(_open(widget.fromStart ? Duration.zero : _savedPlace()));
    unawaited(app.details(_title).then((d) => _tmdbId = d.tmdbId));
    enterPhone();
    wake();
  }

  Duration _savedPlace() {
    final p = app.placeFor(_title, _episode);
    return p != null && p.resumable ? Duration(seconds: p.position - 3) : Duration.zero;
  }

  @override
  void dispose() {
    _closed = true;
    _save();
    _tick.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    disposeHost();
    unawaited(player.dispose());
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.state.reloadPersonal());
    super.dispose();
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
      await player.open(Media('$url', start: at, httpHeaders: const {'User-Agent': XtreamClient.userAgent}));
      if (_closed || id != _openId) return;
      await player.setRate(_speed);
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
    setState(() {
      _position = p;
      _started = true;
    });
    if (app.prefs.on(Flag.autoSkip)) {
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
      unawaited(_open(_position));
      return;
    }
    // Another copy of the same movie, when the source has one.
    if (_episode == null && app.prefs.on(Flag.failover)) {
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
    unawaited(player.seek(at));
    if (!quiet) wake();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Letters go by their place on the keyboard, so they work while it is set to Arabic.
    final place = e.physicalKey;
    if (k == LogicalKeyboardKey.arrowLeft) {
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
      setState(() => side = !side);
    } else if (k == LogicalKeyboardKey.escape) {
      escape();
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
    final show = controls || (!Phone.of(context) && _started && !player.state.playing);
    return stage(
      video: _video,
      onKey: _key,
      onTap: () {
        unawaited(player.playOrPause());
        wake();
      },
      shown: show || _failed,
      onJump: (by) => _seek(_position + Duration(seconds: by), quiet: true),
      layers: [
        if (app.prefs.on(Flag.skipButton) && !mini && _nextIn == null)
          if (_intro case final i?)
            PositionedDirectional(
                end: 30, bottom: Phone.of(context) ? 96 : 170, child: Btn('تخطي المقدمة', () => _seek(i.$2), icon: Icons.fast_forward_rounded)),
        if (!_started && !_failed) const IgnorePointer(child: Center(child: Loading(width: 80))),
        if (show && mini) ExcludeFocus(child: miniBar()),
        if ((show || _failed) && !mini)
          ExcludeFocus(
            child: VodChrome(
              title: _title.name,
              subtitle: e == null ? '' : 'الموسم ${e.season}، الحلقة ${e.number}',
              playing: player.state.playing,
              waiting: !_started || _failed,
              position: _position,
              duration: _duration,
              onPlay: () => unawaited(player.playOrPause()),
              onSeek: _seek,
              onBack: () => unawaited(Navigator.of(context).maybePop()),
              onNext: _hasNext ? () => _playAt(_index + 1) : null,
              top: [volumeControl()],
              bottom: _tools(),
            ),
          ),
        if (side && !mini)
          SideList(
            title: 'الحلقات',
            count: widget.episodes.length,
            now: _index,
            onPick: (i) {
              setState(() => side = false);
              _playAt(i);
            },
            onClose: () => setState(() => side = false),
            row: (i) {
              final x = widget.episodes[i];
              return Row(children: [
                Expanded(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('م${x.season} ح${x.number}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (x.title.isNotEmpty) Text(x.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ]),
                ),
                if (app.episodeSeen(_title, x)) const SeenMark(size: 24),
              ]);
            },
          ),
        if (_failed)
          failure('ما كدرنا نشغله هسه', () {
            _retries = 0;
            unawaited(_open(_position));
          }),
        if (_nextIn case final n?)
          PositionedDirectional(
            end: 30,
            bottom: Phone.of(context) ? 80 : 170,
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

  List<Widget> _tools() {
    final versions = _episode == null ? widget.state.versions(_title) : const <Title>[];
    return [
      if (versions.length > 1)
        menu<Title>(
            Icons.high_quality_rounded,
            'النسخة',
            () => [
                  for (final v in versions)
                    CheckedPopupMenuItem(
                        value: v,
                        checked: v.id == _title.id,
                        child: Text(v.rawName, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ], (v) {
          _title = v;
          _retries = 0;
          unawaited(_open(_position));
        }),
      menu<double>(
          Icons.speed_rounded,
          'السرعة',
          text: _speed == 1 ? null : '${_speed}x',
          () => [
                for (final v in const [.5, .75, 1.0, 1.25, 1.5, 2.0])
                  CheckedPopupMenuItem(value: v, checked: v == _speed, child: Text('${v}x')),
              ], (v) {
        setState(() => _speed = v);
        unawaited(player.setRate(v));
      }),
      ...trackButtons(alwaysSubtitles: true),
      if (widget.episodes.length > 1)
        BarIcon(Icons.format_list_bulleted_rounded, 'الحلقات', () => setState(() => side = !side)),
    ];
  }
}
