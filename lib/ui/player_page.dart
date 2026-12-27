import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/playback.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.state, required this.groups, required this.index});
  final AppState state;
  final List<ChannelGroup> groups;
  final int index;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Playback _play = Playback(widget.state);
  late int _index = widget.index;
  final _focus = FocusNode();
  Timer? _hide;
  bool _controls = true, _full = false, _mini = false;
  Size? _sizeBefore;
  BoxFit _fit = BoxFit.contain;

  @override
  void initState() {
    super.initState();
    // After the first frame: opening a channel updates the recents list behind this page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_play.openGroup(widget.groups[_index]));
    });
    _wake();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _focus.dispose();
    _play.dispose();
    if (Platform.isWindows && (_full || _mini)) unawaited(_restoreWindow());
    super.dispose();
  }

  void _wake() {
    _hide?.cancel();
    if (!_controls) setState(() => _controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  void _step(int by) {
    setState(() => _index = (_index + by) % widget.groups.length);
    unawaited(_play.openGroup(widget.groups[_index]));
    _wake();
  }

  Future<void> _restoreWindow() async {
    await windowManager.setFullScreen(false);
    await windowManager.setAlwaysOnTop(false);
    final s = _sizeBefore;
    if (s != null) await windowManager.setSize(s);
  }

  Future<void> _toggleFull() async {
    if (!Platform.isWindows) return;
    if (_mini) await _toggleMini();
    _full = !_full;
    await windowManager.setFullScreen(_full);
    if (mounted) setState(() {});
  }

  Future<void> _toggleMini() async {
    if (!Platform.isWindows) return;
    if (_mini) {
      _mini = false;
      await _restoreWindow();
    } else {
      if (_full) {
        _full = false;
        await windowManager.setFullScreen(false);
      }
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      _sizeBefore = await windowManager.getSize();
      _mini = true;
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(480, 300));
    }
    if (mounted) setState(() {});
  }

  void _volume(double by) {
    final p = _play.player;
    unawaited(p.setVolume((p.state.volume + by).clamp(0.0, 100.0)));
    _wake();
  }

  double _lastVolume = 100;
  void _mute() {
    final v = _play.player.state.volume;
    if (v > 0) _lastVolume = v;
    unawaited(_play.player.setVolume(v > 0 ? 0 : _lastVolume));
    _wake();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      unawaited(_play.player.playOrPause());
    } else if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      unawaited(_toggleFull());
    } else if (k == LogicalKeyboardKey.keyM) {
      _mute();
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _step(-1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _step(1);
    } else if (k == LogicalKeyboardKey.escape) {
      _full ? unawaited(_toggleFull()) : Navigator.of(context).maybePop();
    } else {
      return KeyEventResult.ignored;
    }
    _wake();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _key,
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) _volume(e.scrollDelta.dy > 0 ? -5 : 5);
            },
            child: MouseRegion(
              cursor: _controls ? MouseCursor.defer : SystemMouseCursors.none,
              onHover: (_) => _wake(),
              child: ListenableBuilder(
                listenable: _play,
                builder: (context, _) => Stack(fit: StackFit.expand, children: [
                  Video(controller: _play.video, controls: NoVideoControls, fit: _fit, fill: Colors.black),
                  GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _wake,
                      onDoubleTap: () => unawaited(_toggleFull())),
                  _statusView(),
                  if (_controls || _play.status == PlaybackStatus.failed)
                    // Keeps the keyboard on the player instead of on the last button pressed.
                    ExcludeFocus(child: _mini ? _miniBar() : _bars(context)),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _statusView() => switch (_play.status) {
        PlaybackStatus.playing => const SizedBox.shrink(),
        PlaybackStatus.failed => Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('القناة ما تشتغل هسه', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              FilledButton(onPressed: () => unawaited(_play.retry()), child: const Text('جرب مرة ثانية')),
            ]),
          ),
        final s => IgnorePointer(
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 14),
                Text(s == PlaybackStatus.connecting ? 'دنفتح القناة' : 'انقطع البث، دنرجع نتصل'),
              ]),
            ),
          ),
      };

  Widget _button(String text, VoidCallback onTap) => TextButton(
        style: TextButton.styleFrom(
          backgroundColor: C.panel,
          foregroundColor: C.text,
          minimumSize: const Size(48, 46),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: onTap,
        child: Text(text),
      );

  Widget _menu<T>(String text, List<PopupMenuEntry<T>> Function() items, void Function(T) onSelected) =>
      PopupMenuButton<T>(
        tooltip: text,
        position: PopupMenuPosition.over,
        onSelected: onSelected,
        onOpened: () => _hide?.cancel(),
        onCanceled: _wake,
        itemBuilder: (_) => items(),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(12)),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
      );

  Widget _playButton() => StreamBuilder<bool>(
        stream: _play.player.stream.playing,
        initialData: _play.player.state.playing,
        builder: (_, s) => FilledButton(
          onPressed: () => unawaited(_play.player.playOrPause()),
          child: Text(s.data ?? false ? 'إيقاف' : 'تشغيل'),
        ),
      );

  Widget _miniBar() => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            _playButton(),
            const SizedBox(width: 8),
            _button('كبّر النافذة', () => unawaited(_toggleMini())),
          ]),
        ),
      );

  Widget _bars(BuildContext context) {
    final g = widget.groups[_index];
    final fav = AppScope.of(context).favorites.contains(g.key);
    final tracks = _play.player.state.tracks;
    final audio = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subs = tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    String label(String id, String? title, String? lang) => title ?? lang ?? 'مسار $id';
    return Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Container(
        color: C.bg.withValues(alpha: .82),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Row(children: [
          _button('رجوع', () => Navigator.of(context).maybePop()),
          const SizedBox(width: 16),
          Expanded(
            child: Text(g.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            tooltip: fav ? 'شيل من المفضلة' : 'أضف للمفضلة',
            onPressed: () => widget.state.toggleFavorite(g),
            icon: Icon(fav ? Icons.favorite : Icons.favorite_border),
          ),
        ]),
      ),
      Container(
        width: double.infinity,
        color: C.bg.withValues(alpha: .92),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _playButton(),
          _button('القناة السابقة', () => _step(-1)),
          _button('القناة التالية', () => _step(1)),
          StreamBuilder<double>(
            stream: _play.player.stream.volume,
            initialData: _play.player.state.volume,
            builder: (_, s) => SizedBox(
              width: 150,
              child: Slider(
                semanticFormatterCallback: (v) => 'الصوت ${v.round()}',
                max: 100,
                value: (s.data ?? 100).clamp(0.0, 100.0),
                onChanged: (v) {
                  unawaited(_play.player.setVolume(v));
                  _wake();
                },
              ),
            ),
          ),
          if (_play.status != PlaybackStatus.connecting || g.variants.length > 1)
            _menu<int>(
              'الجودة: ${_play.auto ? 'تلقائي' : _play.current.quality.label}',
              () => [
                CheckedPopupMenuItem(value: -1, checked: _play.auto, child: const Text('تلقائي')),
                for (final (i, v) in g.variants.indexed)
                  CheckedPopupMenuItem(
                    value: i,
                    checked: !_play.auto && identical(_play.current, v),
                    child: Text('${v.quality.label}  ${v.channel.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              (i) => unawaited(_play.choose(i < 0 ? null : g.variants[i])),
            ),
          if (audio.length > 1)
            _menu<AudioTrack>(
              'اللغة',
              () => [
                for (final t in audio) PopupMenuItem(value: t, child: Text(label(t.id, t.title, t.language))),
              ],
              (t) => unawaited(_play.player.setAudioTrack(t)),
            ),
          if (subs.isNotEmpty)
            _menu<SubtitleTrack>(
              'الترجمة',
              () => [
                PopupMenuItem(value: SubtitleTrack.no(), child: const Text('بدون ترجمة')),
                for (final t in subs) PopupMenuItem(value: t, child: Text(label(t.id, t.title, t.language))),
              ],
              (t) => unawaited(_play.player.setSubtitleTrack(t)),
            ),
          _button(_fit == BoxFit.contain ? 'املأ الشاشة بالصورة' : 'الحجم الأصلي', () {
            setState(() => _fit = _fit == BoxFit.contain ? BoxFit.cover : BoxFit.contain);
          }),
          if (Platform.isWindows) ...[
            _button('نافذة صغيرة', () => unawaited(_toggleMini())),
            _button(_full ? 'صغّر الشاشة' : 'ملء الشاشة', () => unawaited(_toggleFull())),
          ],
        ]),
      ),
    ]);
  }
}
