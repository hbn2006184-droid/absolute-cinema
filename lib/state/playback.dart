import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../data/models.dart';
import '../data/xtream_client.dart';
import 'app_state.dart';
import 'census.dart';
import 'failover.dart';
import 'prefs.dart';
import 'tuning.dart';

enum PlaybackStatus { connecting, playing, reconnecting, failed }

/// Plays one channel at a time and keeps it alive.
class Playback extends ChangeNotifier {
  Playback(this.app) {
    Census.players++;
    video = VideoController(player);
    _subs = [
      // Player error text can contain the stream address, so it is never shown or logged.
      player.stream.error.listen((_) => _errorAt ??= DateTime.now()),
      player.stream.completed.listen((done) {
        if (done && status != PlaybackStatus.failed) _fail();
      }),
      player.stream.position.listen((p) {
        if (p != _position) {
          _position = p;
          _movedAt = DateTime.now();
          _errorAt = null;
        }
      }),
    ];
    _watch = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  final AppState app;
  final Player player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
  late final VideoController video;
  late final List<StreamSubscription<Object?>> _subs;
  late final Timer _watch;
  Timer? _pending;

  late ChannelGroup group;
  Failover? _failover;
  PlaybackStatus status = PlaybackStatus.connecting;
  bool auto = true;
  bool _disposed = false, _tuned = false;
  int _openId = 0, _seconds = 0;
  Duration _position = Duration.zero;
  DateTime _movedAt = DateTime.now();
  DateTime? _playingSince, _errorAt;

  static const stallLimit = Duration(seconds: 15);
  static const errorLimit = Duration(seconds: 4);

  bool get opened => _failover != null;
  ChannelVariant _start(ChannelGroup g) =>
      startingVariant(g.variants, app.dead, most: Quality.values.byName(app.prefs.get(Pick.quality)));
  ChannelVariant get current => _failover!.current;

  Future<void> openGroup(ChannelGroup g) async {
    group = g;
    final fixed = app.store.preferred(app.source, g.key);
    final match = g.variants.where((v) => v.channel.id == fixed).firstOrNull;
    auto = match == null;
    _failover = Failover(g.variants, match ?? _start(g), auto: auto && app.prefs.on(Flag.failover));
    app.watched(g);
    await _open(PlaybackStatus.connecting);
  }

  /// Null goes back to automatic.
  Future<void> choose(ChannelVariant? v) async {
    app.store.setPreferred(app.source, group.key, v?.channel.id);
    auto = v == null;
    _failover = Failover(group.variants, v ?? _start(group), auto: auto && app.prefs.on(Flag.failover));
    await _open(PlaybackStatus.connecting);
  }

  Future<void> retry() => choose(auto ? null : current);

  Future<void> _open(PlaybackStatus next) async {
    final id = ++_openId;
    _pending?.cancel();
    _pending = null;
    status = next;
    _playingSince = null;
    _errorAt = null;
    _position = Duration.zero;
    _movedAt = DateTime.now();
    notifyListeners();
    final native = player.platform;
    if (!_tuned && native is NativePlayer) {
      _tuned = true;
      await native.setProperty('cache', 'yes');
      await native.setProperty('demuxer-readahead-secs', '20');
      await native.setProperty('network-timeout', '15');
      await preferLanguages(player, app.prefs);
    }
    if (_disposed || id != _openId) return;
    final url = app.client!.liveUrl(current.channel.id);
    await player.open(Media('$url', httpHeaders: const {'User-Agent': XtreamClient.userAgent}));
  }

  void _check() {
    if (_disposed || _failover == null || _pending != null || status == PlaybackStatus.failed) return;
    final now = DateTime.now();
    if (!player.state.playing && status == PlaybackStatus.playing) {
      _movedAt = now; // Paused by the viewer.
      return;
    }
    final still = now.difference(_movedAt);
    final error = _errorAt;
    if (still > stallLimit || (error != null && still > errorLimit && now.difference(error) > errorLimit)) {
      _fail();
      return;
    }
    if (_position > Duration.zero && still < const Duration(seconds: 2)) {
      if (++_seconds >= 30) {
        app.logWatching(null, '', _seconds);
        _seconds = 0;
      }
      if (status != PlaybackStatus.playing) {
        status = PlaybackStatus.playing;
        _playingSince = now;
        notifyListeners();
      } else if (_playingSince case final since? when now.difference(since) > const Duration(seconds: 8)) {
        _playingSince = null;
        _failover!.working();
        app.reportHealth(current.channel.id, works: true);
      }
    }
  }

  void _fail() {
    if (_disposed || _pending != null || _failover == null) return;
    final failing = current;
    switch (_failover!.failed()) {
      case Reconnect(:final wait):
        status = PlaybackStatus.reconnecting;
        _pending = Timer(wait, () => _open(PlaybackStatus.reconnecting));
        notifyListeners();
      case SwitchTo():
        app.reportHealth(failing.channel.id, works: false);
        _pending = Timer(Duration.zero, () => _open(PlaybackStatus.reconnecting));
      case GiveUp():
        app.reportHealth(failing.channel.id, works: false);
        status = PlaybackStatus.failed;
        _openId++;
        unawaited(player.stop());
        notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    Census.players--;
    _watch.cancel();
    _pending?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(player.dispose());
    super.dispose();
  }
}
