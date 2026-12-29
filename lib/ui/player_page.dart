import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/playback.dart';
import 'logo.dart';
import 'phone.dart';
import 'player_host.dart';
import 'player_panels.dart';
import 'ticket.dart' show Curtain;
import 'vod_chrome.dart';
import 'widgets.dart' show ChannelLogo;

/// Live channels.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.state, required this.groups, required this.index, this.playing, this.curtain});

  /// Something in front of the page: the channel gets ready behind it, without a sound.
  final Curtain? curtain;

  /// A channel that is already on screen elsewhere; it is not opened again, nor closed with this page.
  final Playback? playing;
  final AppState state;
  final List<ChannelGroup> groups;
  final int index;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with PlayerHost<PlayerPage> {
  late final Playback _play = widget.playing ?? Playback(widget.state);
  bool _asked = false;
  List<Programme>? _guide;
  late final Timer _minute;
  late int _index = widget.index;
  @override
  Player get player => _play.player;
  @override
  AppState get app => widget.state;

  @override
  void initState() {
    super.initState();
    // After the first frame: opening a channel updates the recents list behind this page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.playing == null) unawaited(_play.openGroup(widget.groups[_index]));
    });
    if (widget.curtain case final c? when !c.gone) {
      final loud = player.state.volume;
      unawaited(player.setVolume(0));
      unawaited(c.whenGone.then((_) {
        if (mounted) unawaited(player.setVolume(loud));
      }));
    }
    _play.addListener(_watch);
    _minute = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_askGuide()));
    unawaited(_askGuide());
    enterHost(after: widget.curtain?.whenGone);
    wake();
  }

  @override
  void dispose() {
    widget.curtain?.filmReady();
    _play.removeListener(_watch);
    _minute.cancel();
    disposeHost();
    if (widget.playing == null) _play.dispose();
    super.dispose();
  }

  /// What the channel shows now; the state remembers answers, so asking often costs nothing.
  Future<void> _askGuide() async {
    final g = widget.groups[_index];
    // Passing over channels quickly asks for none of them.
    if (_guide == null) await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted || g.key != widget.groups[_index].key) return;
    final list = await app.guide(g);
    if (mounted && g.key == widget.groups[_index].key) setState(() => _guide = list);
  }

  PlaybackStatus? _was;
  void _watch() {
    if (_play.status != _was) {
      _was = _play.status;
      if (const {PlaybackStatus.playing, PlaybackStatus.failed}.contains(_was)) widget.curtain?.filmReady();
      if (_was == PlaybackStatus.playing) unawaited(measure());
    }
    if (_play.status != PlaybackStatus.failed) {
      _asked = false;
      why = null;
    } else if (!_asked) {
      _asked = true;
      unawaited(askWhy());
    }
  }

  void _step(int by) => _show((_index + by) % widget.groups.length);

  void _show(int i) {
    setState(() {
      _index = i;
      _guide = null;
      badge = '';
    });
    unawaited(_askGuide());
    unawaited(_play.openGroup(widget.groups[i]));
    wake();
  }

  void _channels() {
    setState(() {
      side = !side;
      panel = null;
    });
    wake();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    // Letters go by their place on the keyboard, so they work while it is set to Arabic.
    final place = e.physicalKey;
    if (k == LogicalKeyboardKey.space) {
      unawaited(player.playOrPause());
    } else if (place == PhysicalKeyboardKey.keyF) {
      unawaited(toggleFull());
    } else if (place == PhysicalKeyboardKey.keyM) {
      mute();
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _step(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _step(1);
    } else if (place == PhysicalKeyboardKey.keyL) {
      _channels();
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
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _play,
        builder: (context, _) {
          final failed = _play.status == PlaybackStatus.failed;
          return stage(
            video: _play.video,
            onKey: _key,
            onTap: wake,
            shown: controls || failed,
            layers: [
              if (failed) failure('القناة ما تشتغل هسه', () => unawaited(_play.retry())),
              if (!failed && _play.status != PlaybackStatus.playing)
                IgnorePointer(
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Loading(width: 72),
                      const SizedBox(height: 14),
                      Text(_play.status == PlaybackStatus.connecting ? 'دنفتح القناة' : 'انقطع البث، دنرجع نتصل'),
                    ]),
                  ),
                ),
              // Keeps the keyboard on the player instead of on the last button pressed.
              if (controls || failed || side || panel != null) ExcludeFocus(child: _bars(context, failed)),
              if (side)
                SideList(
                  title: 'القنوات',
                  count: widget.groups.length,
                  now: _index,
                  onPick: _show,
                  onClose: () => setState(() => side = false),
                  row: (i) => Row(children: [
                    ChannelLogo(widget.groups[i], size: 38),
                    const SizedBox(width: 12),
                    Expanded(child: Text(widget.groups[i].name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ]),
                ),
            ],
          );
        },
      );

  Widget _bars(BuildContext context, bool failed) {
    final g = widget.groups[_index];
    final fav = AppScope.of(context).favorites.contains(g.key);
    final phone = Phone.of(context);
    final now = DateTime.now();
    final guide = _guide?.where((p) => p.end.isAfter(now)).toList();
    final on = guide?.where((p) => !p.start.isAfter(now)).firstOrNull;
    PlayerTab tab(String label, String name) => PlayerTab(label, () => togglePanel(name), on: panel == name);
    final known = _play.opened;
    return PlayerChrome(
      name: PlayingName(name: g.name, under: on?.title ?? '', mark: ChannelLogo(g, size: phone ? 40 : 60)),
      badge: badge,
      onBack: () => unawaited(Navigator.of(context).maybePop()),
      centre: failed
          ? const []
          : [
              BarIcon.soft(Icons.skip_previous_rounded, 'القناة السابقة', () => _step(-1), size: phone ? 50 : 58),
              // The film strip turns here until the picture comes.
              if (_play.status == PlaybackStatus.playing) playButton(phone ? 62 : 72) else const SizedBox(width: 190),
              BarIcon.soft(Icons.skip_next_rounded, 'القناة التالية', () => _step(1), size: phone ? 50 : 58),
            ],
      tools: [
        BarIcon.plain(fav ? Icons.favorite : Icons.favorite_border, fav ? 'شيل من المفضلة' : 'أضف للمفضلة', () {
          widget.state.toggleFavorite(g);
          wake();
        }),
        ...trackTools(),
        sizeTool(),
        ...windowTools(),
      ],
      bar: on == null ? null : ProgrammeBar(start: on.start, end: on.end, done: on.progress(now)),
      tabs: [
        PlayerTab('القنوات', _channels, on: side),
        tab('الجدول', 'guide'),
        if (known) tab('الجودة', 'quality'),
      ],
      panel: switch (panel) {
        'guide' => GuidePanel(guide: guide, now: now),
        'quality' when known => ChoicePanel(
            options: ['تلقائي', for (final v in g.variants) '${v.quality.label}  ${v.channel.name}'],
            now: _play.auto ? 0 : g.variants.indexWhere((v) => identical(v, _play.current)) + 1,
            onPick: (i) {
              togglePanel(null);
              unawaited(_play.choose(i == 0 ? null : g.variants[i - 1]));
            }),
        _ => null,
      },
    );
  }
}
