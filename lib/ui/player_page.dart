import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/playback.dart';
import 'player_host.dart';

/// Live channels.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.state, required this.groups, required this.index});
  final AppState state;
  final List<ChannelGroup> groups;
  final int index;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with PlayerHost<PlayerPage> {
  late final Playback _play = Playback(widget.state);
  late int _index = widget.index;
  @override
  Player get player => _play.player;

  @override
  void initState() {
    super.initState();
    // After the first frame: opening a channel updates the recents list behind this page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_play.openGroup(widget.groups[_index]));
    });
    wake();
  }

  @override
  void dispose() {
    disposeHost();
    _play.dispose();
    super.dispose();
  }

  void _step(int by) {
    setState(() => _index = (_index + by) % widget.groups.length);
    unawaited(_play.openGroup(widget.groups[_index]));
    wake();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      unawaited(player.playOrPause());
    } else if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      unawaited(toggleFull());
    } else if (k == LogicalKeyboardKey.keyM) {
      mute();
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _step(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _step(1);
    } else if (k == LogicalKeyboardKey.escape) {
      escape();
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
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text(_play.status == PlaybackStatus.connecting ? 'دنفتح القناة' : 'انقطع البث، دنرجع نتصل'),
                    ]),
                  ),
                ),
              // Keeps the keyboard on the player instead of on the last button pressed.
              if (controls || failed) ExcludeFocus(child: mini ? miniBar() : _bars(context)),
            ],
          );
        },
      );

  Widget _bars(BuildContext context) {
    final g = widget.groups[_index];
    final fav = AppScope.of(context).favorites.contains(g.key);
    return Stack(children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: topShade,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Row(children: [
            BarIcon(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop())),
            const SizedBox(width: 16),
            Expanded(
                child: Text(g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            BarIcon(fav ? Icons.favorite : Icons.favorite_border, fav ? 'شيل من المفضلة' : 'أضف للمفضلة',
                () => widget.state.toggleFavorite(g)),
            const SizedBox(width: 8),
            volumeControl(),
          ]),
        ),
      ),
      Positioned(
        bottom: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: bottomShade,
          padding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
          child: Row(children: [
            playButton(size: 58, filled: true),
            const SizedBox(width: 10),
            BarIcon(Icons.keyboard_arrow_up_rounded, 'القناة السابقة', () => _step(-1)),
            const SizedBox(width: 6),
            BarIcon(Icons.keyboard_arrow_down_rounded, 'القناة التالية', () => _step(1)),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                if (_play.status != PlaybackStatus.connecting || g.variants.length > 1)
                  menu<int>(
                      Icons.high_quality_rounded,
                      'الجودة',
                      text: _play.auto ? 'تلقائي' : _play.current.quality.label,
                      () => [
                            CheckedPopupMenuItem(value: -1, checked: _play.auto, child: const Text('تلقائي')),
                            for (final (i, v) in g.variants.indexed)
                              CheckedPopupMenuItem(
                                value: i,
                                checked: !_play.auto && identical(_play.current, v),
                                child: Text('${v.quality.label}  ${v.channel.name}',
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                      (i) => unawaited(_play.choose(i < 0 ? null : g.variants[i]))),
                ...trackButtons(),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }
}
