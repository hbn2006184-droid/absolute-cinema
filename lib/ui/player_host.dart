import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../core/theme.dart';

/// What both players share: hiding controls, window modes, volume and the frame around the picture.
mixin PlayerHost<T extends StatefulWidget> on State<T> {
  Player get player;
  final focus = FocusNode();
  Timer? _hide;
  bool controls = true, full = false, mini = false;
  Size? _sizeBefore;
  BoxFit fit = BoxFit.contain;
  double _lastVolume = 100;

  void disposeHost() {
    _hide?.cancel();
    focus.dispose();
    if (Platform.isWindows && (full || mini)) unawaited(_restoreWindow());
  }

  void holdControls() => _hide?.cancel();

  void wake() {
    if (!mounted) return;
    _hide?.cancel();
    if (!controls) setState(() => controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => controls = false);
    });
  }

  Future<void> _restoreWindow() async {
    await windowManager.setFullScreen(false);
    await windowManager.setAlwaysOnTop(false);
    final s = _sizeBefore;
    if (s != null) await windowManager.setSize(s);
  }

  Future<void> toggleFull() async {
    if (!Platform.isWindows) return;
    if (mini) await toggleMini();
    full = !full;
    await windowManager.setFullScreen(full);
    if (mounted) setState(() {});
  }

  Future<void> toggleMini() async {
    if (!Platform.isWindows) return;
    if (mini) {
      mini = false;
      await _restoreWindow();
    } else {
      if (full) {
        full = false;
        await windowManager.setFullScreen(false);
      }
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      _sizeBefore = await windowManager.getSize();
      mini = true;
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(480, 300));
    }
    if (mounted) setState(() {});
  }

  void escape() => full ? unawaited(toggleFull()) : unawaited(Navigator.of(context).maybePop());

  void volume(double by) {
    unawaited(player.setVolume((player.state.volume + by).clamp(0.0, 100.0)));
    wake();
  }

  void mute() {
    final v = player.state.volume;
    if (v > 0) _lastVolume = v;
    unawaited(player.setVolume(v > 0 ? 0 : _lastVolume));
    wake();
  }

  void toggleFit() => setState(() => fit = fit == BoxFit.contain ? BoxFit.cover : BoxFit.contain);

  /// The picture with keyboard, wheel and mouse handling, and [layers] above it.
  Widget stage(
          {required VideoController video,
          required FocusOnKeyEventCallback onKey,
          required VoidCallback onTap,
          required bool shown,
          required List<Widget> layers}) =>
      Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: focus,
          autofocus: true,
          onKeyEvent: onKey,
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) volume(e.scrollDelta.dy > 0 ? -5 : 5);
            },
            child: MouseRegion(
              cursor: shown ? MouseCursor.defer : SystemMouseCursors.none,
              onHover: (_) => wake(),
              child: Stack(fit: StackFit.expand, children: [
                Video(controller: video, controls: null, fit: fit, fill: Colors.black),
                GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap,
                    onDoubleTap: () => unawaited(toggleFull())),
                ...layers,
              ]),
            ),
          ),
        ),
      );

  Widget failure(String text, VoidCallback again) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          FilledButton(onPressed: again, child: const Text('جرب مرة ثانية')),
        ]),
      );

  Widget playButton({double size = 48, bool filled = false}) => StreamBuilder<bool>(
        stream: player.stream.playing,
        initialData: player.state.playing,
        builder: (_, s) {
          final on = s.data ?? false;
          return BarIcon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, on ? 'إيقاف' : 'تشغيل',
              () => unawaited(player.playOrPause()),
              size: size, filled: filled);
        },
      );

  Widget miniBar() => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            playButton(),
            const SizedBox(width: 8),
            BarIcon(Icons.open_in_full_rounded, 'كبّر النافذة', () => unawaited(toggleMini())),
          ]),
        ),
      );

  Widget volumeControl() => StreamBuilder<double>(
        stream: player.stream.volume,
        initialData: player.state.volume,
        builder: (_, s) => VolumeControl(
          value: s.data ?? 100,
          onMute: mute,
          onChanged: (v) {
            unawaited(player.setVolume(v));
            wake();
          },
        ),
      );

  BarMenu<V> menu<V>(IconData icon, String tip, List<PopupMenuEntry<V>> Function() items, void Function(V) onSelected,
          {String? text}) =>
      BarMenu<V>(
          icon: icon,
          tip: tip,
          text: text,
          items: items,
          onSelected: onSelected,
          onOpened: holdControls,
          onClosed: wake);

  /// Audio, subtitle, picture size and window buttons, the same in both players.
  List<Widget> trackButtons({bool alwaysSubtitles = false}) {
    final audio = player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subs = player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    String name(String id, String? title, String? language) => title ?? language ?? 'مسار $id';
    final now = player.state.track;
    return [
      if (subs.isNotEmpty || alwaysSubtitles)
        menu<SubtitleTrack>(
            Icons.subtitles_rounded,
            'الترجمة',
            () => [
                  PopupMenuItem(
                      value: SubtitleTrack.no(), child: Text(subs.isEmpty ? 'ماكو ترجمة مرفقة' : 'بدون ترجمة')),
                  for (final t in subs)
                    CheckedPopupMenuItem(
                        value: t, checked: now.subtitle.id == t.id, child: Text(name(t.id, t.title, t.language))),
                ],
            (t) => unawaited(player.setSubtitleTrack(t))),
      if (audio.length > 1)
        menu<AudioTrack>(
            Icons.graphic_eq_rounded,
            'لغة الصوت',
            () => [
                  for (final t in audio)
                    CheckedPopupMenuItem(
                        value: t, checked: now.audio.id == t.id, child: Text(name(t.id, t.title, t.language))),
                ],
            (t) => unawaited(player.setAudioTrack(t))),
      BarIcon(Icons.aspect_ratio_rounded, fit == BoxFit.contain ? 'املأ الشاشة بالصورة' : 'الحجم الأصلي', toggleFit),
      if (Platform.isWindows) ...[
        BarIcon(Icons.picture_in_picture_alt_rounded, 'نافذة صغيرة', () => unawaited(toggleMini())),
        BarIcon(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
            full ? 'صغّر الشاشة' : 'ملء الشاشة', () => unawaited(toggleFull())),
      ],
    ];
  }
}

const topShade = BoxDecoration(
    gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE6101218), Color(0x00101218)]));
const bottomShade = BoxDecoration(
    gradient: LinearGradient(
        begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xF2101218), Color(0x00101218)]));

class BarIcon extends StatelessWidget {
  const BarIcon(this.icon, this.tip, this.onTap, {super.key, this.size = 48, this.filled = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final double size;
  final bool filled;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tip,
        style: IconButton.styleFrom(
          backgroundColor: filled ? Theme.of(context).colorScheme.primary : const Color(0xB3101218),
          foregroundColor: filled ? C.onAccent : C.text,
          fixedSize: Size(size, size),
        ),
        iconSize: size * .52,
        onPressed: onTap,
        icon: Icon(icon),
      );
}

class VolumeControl extends StatelessWidget {
  const VolumeControl({super.key, required this.value, required this.onChanged, required this.onMute});
  final double value;
  final void Function(double) onChanged;
  final VoidCallback onMute;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        BarIcon(value > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded,
            value > 0 ? 'كتم الصوت' : 'رجّع الصوت', onMute),
        SizedBox(
          width: 130,
          height: 48,
          child: Slider(
              semanticFormatterCallback: (v) => 'الصوت ${v.round()}',
              max: 100,
              value: value.clamp(0.0, 100.0),
              onChanged: onChanged),
        ),
      ]);
}

/// A menu that opens from a bar icon and keeps the controls on screen while open.
class BarMenu<V> extends StatelessWidget {
  const BarMenu(
      {super.key,
      required this.icon,
      required this.tip,
      this.text,
      required this.items,
      required this.onSelected,
      required this.onOpened,
      required this.onClosed});
  final IconData icon;
  final String tip;
  final String? text;
  final List<PopupMenuEntry<V>> Function() items;
  final void Function(V) onSelected;
  final VoidCallback onOpened, onClosed;
  @override
  Widget build(BuildContext context) => PopupMenuButton<V>(
        tooltip: tip,
        position: PopupMenuPosition.over,
        onOpened: onOpened,
        onCanceled: onClosed,
        onSelected: (v) {
          onSelected(v);
          onClosed();
        },
        itemBuilder: (_) => items(),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(color: const Color(0xB3101218), borderRadius: BorderRadius.circular(24)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 24),
            if (text != null) ...[
              const SizedBox(width: 8),
              Text(text!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      );
}
