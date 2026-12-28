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
import 'open.dart' show openPersonInstead, openTitleInstead;
import 'player_host.dart';
import 'player_panels.dart';
import 'ticket.dart' show Curtain;
import 'vod_chrome.dart';
import 'widgets.dart' show Btn;

/// Movies and episodes: remembers the place, retries, and moves on to the next episode.
class VodPlayerPage extends StatefulWidget {
  const VodPlayerPage(
      {super.key,
      required this.state,
      required this.title,
      required this.episodes,
      required this.index,
      this.fromStart = false,
      this.curtain});
  final AppState state;
  final Title title;

  /// Empty for a movie.
  final List<Episode> episodes;
  final int index;
  final bool fromStart;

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
    if (widget.curtain case final c? when !c.gone && !_started) {
      unawaited(player.pause());
      c.filmReady();
    }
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
    panel = null;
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

  KeyEventResult _panelKey(String p) {
    togglePanel(p);
    return KeyEventResult.handled;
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
    final show = controls || panel != null || (!Phone.of(context) && _started && !player.state.playing);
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
        if (app.prefs.on(Flag.skipButton) && panel == null && _nextIn == null)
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
              corner: corner(),
              centre: !_started || _failed ? const [] : _centre(),
              tools: _tools(),
              bar: SeekBar(position: _position, duration: _duration, onSeek: _seek),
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

  List<Title> get _versions => _episode == null ? app.versions(_title) : const [];

  List<PlayerTab> _tabs() {
    PlayerTab tab(String label, String name) => PlayerTab(label, () => togglePanel(name), on: panel == name);
    return [
      tab('معلومات', 'info'),
      if (widget.episodes.length > 1) tab('الحلقات', 'episodes'),
      if (_hasNext) PlayerTab('الحلقة التالية', () => _playAt(_index + 1), icon: Icons.skip_next_rounded),
      if (_people.isNotEmpty) tab('الممثلين', 'people'),
      if (_similar.isNotEmpty) tab('مشابه', 'similar'),
      if (_versions.length > 1) tab('النسخة', 'versions'),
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
      sizeTool(),
    ];
  }
}
