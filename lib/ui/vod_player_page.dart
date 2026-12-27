import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/models.dart';
import '../data/xtream_client.dart';
import '../state/app_state.dart';
import 'player_host.dart';
import 'vod_chrome.dart';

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
    wake();
  }

  Duration _savedPlace() {
    final s = widget.state;
    final p = s.store.progress(s.source).where((p) => p.kind == _title.kind && p.itemId == _itemId).firstOrNull;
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
      await player.open(Media('$url', start: at, httpHeaders: const {'User-Agent': XtreamClient.userAgent}));
      if (_closed || id != _openId) return;
      await player.setRate(_speed);
    } catch (_) {
      _errorAt ??= DateTime.now();
    }
  }

  void _moved(Duration p) {
    // Zero is what a newly opened file reports before it plays.
    if (!mounted || p == Duration.zero || p == _position) return;
    setState(() {
      _position = p;
      _started = true;
    });
    _movedAt = DateTime.now();
    _errorAt = null;
    if ((p.inSeconds - _savedAt).abs() >= 10) {
      _savedAt = p.inSeconds;
      _retries = 0;
      _save();
    }
  }

  void _save() {
    if (!_started || _duration.inSeconds < 60) return;
    final e = _episode;
    final pos = _position.inSeconds, dur = _duration.inSeconds;
    widget.state.saveProgress(Progress(
        kind: _title.kind,
        itemId: _itemId,
        titleKey: _title.key,
        titleId: _title.id,
        season: e?.season ?? 0,
        episode: e?.number ?? 0,
        position: pos,
        duration: dur,
        done: pos >= dur * .95,
        at: DateTime.now().microsecondsSinceEpoch));
  }

  void _check() {
    if (!mounted || _failed) return;
    if (_nextIn case final n?) {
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
    if (_episode == null) {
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
  }

  void _ended() {
    // A cut connection also reports the end, long before the real one.
    if (_duration > Duration.zero && _position < _duration * .97) return _trouble();
    _save();
    if (_hasNext) {
      setState(() => _nextIn = 8);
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

  void _seek(Duration to) {
    final end = _duration - const Duration(seconds: 2);
    final at = to < Duration.zero ? Duration.zero : (end > Duration.zero && to > end ? end : to);
    _movedAt = DateTime.now();
    unawaited(player.seek(at));
    wake();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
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
    } else if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      unawaited(toggleFull());
    } else if (k == LogicalKeyboardKey.keyM) {
      mute();
    } else if (k == LogicalKeyboardKey.keyN && _hasNext) {
      _playAt(_index + 1);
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
    final show = controls || (_started && !player.state.playing);
    return stage(
      video: _video,
      onKey: _key,
      onTap: () {
        unawaited(player.playOrPause());
        wake();
      },
      shown: show || _failed,
      layers: [
        if (!_started && !_failed) const IgnorePointer(child: Center(child: CircularProgressIndicator())),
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
        if (_failed)
          failure('ما كدرنا نشغله هسه', () {
            _retries = 0;
            unawaited(_open(_position));
          }),
        if (_nextIn case final n?)
          PositionedDirectional(
            end: 30,
            bottom: 170,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: const Color(0xF21E222C), borderRadius: BorderRadius.circular(18)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('الحلقة التالية بعد $n'),
                const SizedBox(width: 16),
                FilledButton(onPressed: () => _playAt(_index + 1), child: const Text('شغّلها')),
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
    ];
  }
}
