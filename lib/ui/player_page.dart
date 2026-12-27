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
import 'widgets.dart' show ChannelLogo;

/// Live channels.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.state, required this.groups, required this.index, this.playing});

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
    _play.addListener(_watch);
    enterPhone();
    wake();
  }

  @override
  void dispose() {
    _play.removeListener(_watch);
    disposeHost();
    if (widget.playing == null) _play.dispose();
    super.dispose();
  }

  void _watch() {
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
    setState(() => _index = i);
    unawaited(_play.openGroup(widget.groups[i]));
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
              if (controls || failed || side) ExcludeFocus(child: mini ? miniBar() : _bars(context)),
              if (side && !mini)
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

  Widget _bars(BuildContext context) {
    final g = widget.groups[_index];
    final fav = AppScope.of(context).favorites.contains(g.key);
    final phone = Phone.of(context);
    final cut = MediaQuery.paddingOf(context);
    return Stack(children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: topShade,
          padding: phone
              ? EdgeInsets.fromLTRB(16 + cut.left, 10, 16 + cut.right, 24)
              : const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Row(children: [
            BarIcon(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop())),
            const SizedBox(width: 16),
            Expanded(
                child: Text(g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: phone ? 17 : 22, fontWeight: FontWeight.w700))),
            BarIcon(fav ? Icons.favorite : Icons.favorite_border, fav ? 'شيل من المفضلة' : 'أضف للمفضلة',
                () => widget.state.toggleFavorite(g)),
            if (!phone) ...[const SizedBox(width: 8), volumeControl()],
          ]),
        ),
      ),
      Positioned(
        bottom: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: bottomShade,
          padding: phone
              ? EdgeInsets.fromLTRB(16 + cut.left, 24, 16 + cut.right, 12 + cut.bottom * .5)
              : const EdgeInsets.fromLTRB(20, 50, 20, 20),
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
                BarIcon(Icons.format_list_bulleted_rounded, 'القنوات', () => setState(() => side = !side)),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }
}
