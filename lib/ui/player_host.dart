import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../core/theme.dart';
import '../data/subtitles_client.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import '../state/tuning.dart' as tuning;
import 'logo.dart';
import 'motion.dart';
import 'phone.dart';
import 'phone_player.dart';
import 'widgets.dart' show Btn, Tone;
import 'window.dart';

/// What both players share: hiding controls, window modes, volume and the frame around the picture.
mixin PlayerHost<T extends StatefulWidget> on State<T> {
  Player get player;
  AppState get app;

  /// What subtitle search looks for; null hides it.
  ({String name, int? tmdbId, int? season, int? episode})? get wanted => null;

  /// Name the delays are kept under; null hides them.
  String? get delayKey => null;

  /// The list beside the picture: episodes or channels.
  bool side = false;

  /// Why playback failed, when the source can tell.
  String? why;
  final focus = FocusNode();
  Timer? _hide;
  bool controls = true, mini = false;

  /// Whether this player made the window full, and so puts it back on the way out.
  bool _filled = false;
  bool get full => AppWindow.full.value;
  Size? _sizeBefore;
  late BoxFit fit = app.prefs.get(Pick.fit) == 'cover' ? BoxFit.cover : BoxFit.contain;
  double subDelay = 0, audioDelay = 0;
  double _lastVolume = 100;

  /// A phone lies down for the picture and hides its own bars.
  void enterPhone() {
    if (!Phone.device) return;
    unawaited(SystemChrome.setPreferredOrientations(
        const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  void disposeHost() {
    if (Phone.device) {
      unawaited(PhoneScreen.stand());
      unawaited(PhoneScreen.restoreLight());
    }
    _hide?.cancel();
    focus.dispose();
    if (mini) unawaited(_restoreWindow());
    if (_filled) unawaited(AppWindow.setFull(false));
  }

  /// Reads the delays kept for this title and applies them.
  Future<void> loadDelays() async {
    final key = delayKey;
    if (key == null) return;
    final (subs, audio) = app.prefs.on(Flag.keepDelay) ? app.store.delays(app.source, key) : (0.0, 0.0);
    subDelay = subs;
    audioDelay = audio;
    await tuning.setDelays(player, subDelay, audioDelay);
  }

  void _delay({double? subs, double? audio}) {
    subDelay = subs ?? subDelay;
    audioDelay = audio ?? audioDelay;
    unawaited(tuning.setDelays(player, subDelay, audioDelay));
    final key = delayKey;
    if (key != null && app.prefs.on(Flag.keepDelay)) app.store.setDelays(app.source, key, subDelay, audioDelay);
  }

  /// After a failure, asks the source whether another device holds the only connection.
  Future<void> askWhy() async {
    final info = await app.checkAccount();
    if (!mounted || info == null || !info.full) return;
    setState(() => why = info.maxConnections == 1
        ? 'اشتراكك يسمح بجهاز واحد، ويبين أكو جهاز ثاني شغال عليه هسه'
        : 'اشتراكك يسمح بـ ${info.maxConnections} أجهزة سوة، ويبين كلها شغالة هسه');
  }

  SubtitleViewConfiguration get _subtitleLook {
    final p = app.prefs;
    final size = switch (p.get(Pick.subSize)) { 's' => 34.0, 'l' => 56.0, 'xl' => 70.0, _ => 44.0 };
    final color = switch (p.get(Pick.subColor)) {
      'yellow' => const Color(0xFFFFE066),
      'green' => const Color(0xFF9BE7A8),
      'blue' => const Color(0xFF9AD4FF),
      _ => Colors.white,
    };
    return SubtitleViewConfiguration(
      style: subtitleStyle(p, size, color),
      padding: switch (p.get(Pick.subPlace)) {
        'raised' => const EdgeInsets.fromLTRB(24, 0, 24, 130),
        'top' => EdgeInsets.fromLTRB(24, 0, 24, (MediaQuery.sizeOf(context).height - 170).clamp(24.0, 4000.0)),
        _ => const EdgeInsets.fromLTRB(24, 0, 24, 40),
      },
    );
  }

  void holdControls() => _hide?.cancel();

  void wake() {
    if (!mounted) return;
    _hide?.cancel();
    if (!controls) setState(() => controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !side) setState(() => controls = false);
    });
  }

  Future<void> _restoreWindow() async {
    await windowManager.setAlwaysOnTop(false);
    final s = _sizeBefore;
    if (s != null) await windowManager.setSize(s);
  }

  Future<void> toggleFull() async {
    if (!Platform.isWindows) return;
    if (mini) await toggleMini();
    _filled = !full;
    await AppWindow.toggle();
    if (mounted) {
      focus.requestFocus();
      setState(() {});
    }
  }

  Future<void> toggleMini() async {
    if (!Platform.isWindows) return;
    if (mini) {
      mini = false;
      await _restoreWindow();
    } else {
      if (full) {
        await AppWindow.setFull(false);
      }
      if (await windowManager.isMaximized()) await windowManager.unmaximize();
      _sizeBefore = await windowManager.getSize();
      mini = true;
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(480, 300));
    }
    if (mounted) setState(() {});
  }

  void escape() => side ? setState(() => side = false) : full && _filled ? unawaited(toggleFull()) : unawaited(Navigator.of(context).maybePop());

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
          void Function(int seconds)? onJump,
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
                Video(
                    controller: video,
                    controls: null,
                    fit: fit,
                    fill: Colors.black,
                    subtitleViewConfiguration: _subtitleLook),
                if (Phone.of(context))
                  PhoneGestures(
                    onTap: () {
                      if (!controls) return wake();
                      _hide?.cancel();
                      setState(() => controls = side = false);
                    },
                    onJump: onJump,
                    volume: () => player.state.volume,
                    setVolume: (v) => unawaited(player.setVolume(v)),
                  )
                else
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
          Text(text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          if (why != null) ...[
            const SizedBox(height: 10),
            Text(why!, style: const TextStyle(color: C.warn)),
          ],
          const SizedBox(height: 18),
          Btn('جرب مرة ثانية', () {
            why = null;
            again();
          }),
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

  Future<void> _findSubtitle() async {
    holdControls();
    if (app.subtitlesKey.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('تحتاج مفتاح OpenSubtitles'),
          content: const Text('ضيفه من الإعدادات، قسم الترجمة، وبعدها يشتغل البحث من هنا.'),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('تمام'))],
        ),
      );
    } else {
      final track =
          await showDialog<SubtitleTrack>(context: context, builder: (_) => _SubtitleSearch(app: app, wanted: wanted!));
      if (track != null && mounted) await player.setSubtitleTrack(track);
    }
    if (mounted) {
      focus.requestFocus();
      wake();
    }
  }

  Future<void> _showDelays() async {
    holdControls();
    await showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (_, redraw) => Dialog(
          child: SizedBox(
            width: 440,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _DelayRow('تأخير الترجمة', subDelay, (v) => redraw(() => _delay(subs: v))),
                _DelayRow('تأخير الصوت', audioDelay, (v) => redraw(() => _delay(audio: v))),
                const SizedBox(height: 10),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => redraw(() => _delay(subs: 0, audio: 0)), child: const Text('صفّرهم')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      focus.requestFocus();
      wake();
    }
  }

  /// Audio, subtitle, picture size and window buttons, the same in both players.
  List<Widget> trackButtons({bool alwaysSubtitles = false}) {
    final audio = player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subs = player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    String name(String id, String? title, String? language) => title ?? language ?? 'مسار $id';
    final now = player.state.track;
    return [
      if (subs.isNotEmpty || alwaysSubtitles)
        menu<Object>(
            Icons.subtitles_rounded,
            'الترجمة',
            () => [
                  PopupMenuItem(
                      value: SubtitleTrack.no(), child: Text(subs.isEmpty ? 'ماكو ترجمة مرفقة' : 'بدون ترجمة')),
                  for (final t in subs)
                    CheckedPopupMenuItem(
                        value: t, checked: now.subtitle.id == t.id, child: Text(name(t.id, t.title, t.language))),
                  if (wanted != null) const PopupMenuItem(value: 'find', child: Text('دوّر على ترجمة')),
                ],
            (t) => t is SubtitleTrack ? unawaited(player.setSubtitleTrack(t)) : unawaited(_findSubtitle())),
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
      if (delayKey != null) BarIcon(Icons.av_timer_rounded, 'تأخير الترجمة والصوت', () => unawaited(_showDelays())),
      BarIcon(Icons.aspect_ratio_rounded, fit == BoxFit.contain ? 'املأ الشاشة بالصورة' : 'الحجم الأصلي', toggleFit),
      if (Platform.isWindows) ...[
        BarIcon(Icons.picture_in_picture_alt_rounded, 'نافذة صغيرة', () => unawaited(toggleMini())),
        BarIcon(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
            full ? 'صغّر الشاشة' : 'ملء الشاشة', () => unawaited(toggleFull())),
      ],
    ];
  }
}

TextStyle subtitleStyle(Prefs p, double size, Color color) => TextStyle(
      fontFamily: 'Alexandria',
      fontSize: size,
      height: 1.45,
      color: color,
      fontWeight: p.on(Flag.subBold) ? FontWeight.w700 : FontWeight.w500,
      backgroundColor: switch (p.get(Pick.subBack)) {
        'none' => Colors.transparent,
        'full' => Colors.black,
        _ => const Color(0x99000000),
      },
      shadows: switch (p.get(Pick.subEdge)) {
        'shadow' => const [Shadow(offset: Offset(2, 3), blurRadius: 5)],
        'outline' => const [
            Shadow(offset: Offset(-2, -2)), Shadow(offset: Offset(2, -2)), Shadow(offset: Offset(-2, 2)), Shadow(offset: Offset(2, 2)),
          ],
        _ => null,
      },
    );

/// A list over the end of the picture, opened from the bar: episodes or channels.
class SideList extends StatefulWidget {
  const SideList(
      {super.key,
      required this.title,
      required this.count,
      required this.now,
      required this.row,
      required this.onPick,
      required this.onClose});
  final String title;
  final int count, now;
  final Widget Function(int i) row;
  final void Function(int) onPick;
  final VoidCallback onClose;
  @override
  State<SideList> createState() => _SideListState();
}

class _SideListState extends State<SideList> {
  static const _height = 70.0;
  late final _scroll = ScrollController(initialScrollOffset: (widget.now - 3).clamp(0, 1 << 20) * _height);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PositionedDirectional(
        end: 0,
        top: 0,
        bottom: 0,
        width: Phone.of(context) ? 330 : 390,
        child: Material(
          color: const Color(0xF20A0A0C),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 18, 10, 8),
              child: Row(children: [
                Expanded(child: Text(widget.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                IconButton(tooltip: 'إغلاق', onPressed: widget.onClose, icon: const Icon(Icons.close)),
              ]),
            ),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                itemExtent: _height,
                itemCount: widget.count,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  child: Material(
                    color: i == widget.now ? C.red : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => widget.onPick(i),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Align(alignment: AlignmentDirectional.centerStart, child: widget.row(i))),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
}

class _DelayRow extends StatelessWidget {
  const _DelayRow(this.name, this.value, this.onChange);
  final String name;
  final double value;
  final void Function(double) onChange;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: Text(name, style: const TextStyle(fontSize: 16))),
          IconButton(
              tooltip: 'أبكر', onPressed: () => onChange(value - .25), icon: const Icon(Icons.remove_rounded)),
          SizedBox(
              width: 84,
              child: Text('${value.toStringAsFixed(2)} ث',
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))),
          IconButton(tooltip: 'أأخر', onPressed: () => onChange(value + .25), icon: const Icon(Icons.add_rounded)),
        ]),
      );
}

class _SubtitleSearch extends StatefulWidget {
  const _SubtitleSearch({required this.app, required this.wanted});
  final AppState app;
  final ({String name, int? tmdbId, int? season, int? episode}) wanted;
  @override
  State<_SubtitleSearch> createState() => _SubtitleSearchState();
}

class _SubtitleSearchState extends State<_SubtitleSearch> {
  late final _client = SubtitlesClient(widget.app.subtitlesKey);
  late String _language = widget.app.prefs.get(Pick.subLang) == 'en' ? 'en' : 'ar';
  List<FoundSubtitle>? _list;
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<void> _find() async {
    setState(() {
      _list = null;
      _problem = null;
    });
    final w = widget.wanted;
    try {
      final list = await _client.find(
          language: _language, name: w.name, tmdbId: w.tmdbId, season: w.season, episode: w.episode);
      if (mounted) setState(() => _list = list);
    } on SubtitlesException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  Future<void> _use(FoundSubtitle s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = await _client.download(s);
      if (mounted) Navigator.pop(context, SubtitleTrack.data(text, title: s.name, language: s.language));
    } on SubtitlesException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
        child: SizedBox(
          width: 620,
          height: 560,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(26, 18, 14, 8),
              child: Row(children: [
                const Expanded(
                    child: Text('دوّر على ترجمة', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
                for (final e in const {'ar': 'عربي', 'en': 'إنكليزي'}.entries)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: Btn(e.value, () {
                      _language = e.key;
                      unawaited(_find());
                    }, tone: _language == e.key ? Tone.red : Tone.quiet, height: 40),
                  ),
                IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ]),
            ),
            Expanded(
              child: _problem != null
                  ? Center(child: Text(_problem!))
                  : _list == null || _busy
                      ? const Center(child: Loading())
                      : _list!.isEmpty
                          ? const Center(child: Text('ماكو ترجمة بهاي اللغة', style: TextStyle(color: C.muted)))
                          : ListView(children: [
                              for (final s in _list!)
                                ListTile(
                                    title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                                    subtitle: Text('نزّلها ${s.downloads} مرة'),
                                    onTap: () => unawaited(_use(s))),
                            ]),
            ),
          ]),
        ),
      );
}

const topShade = BoxDecoration(
    gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE60A0A0C), Color(0x000A0A0C)]));
const bottomShade = BoxDecoration(
    gradient: LinearGradient(
        begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xF20A0A0C), Color(0x000A0A0C)]));

class BarIcon extends StatelessWidget {
  const BarIcon(this.icon, this.tip, this.onTap, {super.key, this.size = 48, this.filled = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final double size;
  final bool filled;
  @override
  Widget build(BuildContext context) => Lift(
        radius: size,
        scale: 1.08,
        child: IconButton(
          tooltip: tip,
          style: IconButton.styleFrom(
            backgroundColor: filled ? C.red : C.glass,
            foregroundColor: Colors.white,
            fixedSize: Size(size, size),
          ),
          iconSize: size * .52,
          onPressed: onTap,
          icon: Icon(icon),
        ),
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
          decoration: BoxDecoration(color: const Color(0xB30A0A0C), borderRadius: BorderRadius.circular(24)),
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
