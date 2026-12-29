import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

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

  /// The list of channels beside the picture.
  bool side = false;

  /// The panel open under the bar.
  String? panel;

  /// Why playback failed, when the source can tell.
  String? why;
  final focus = FocusNode();
  Timer? _hide;
  bool controls = true;
  bool get full => AppWindow.full.value;
  final _picture = GlobalKey<VideoState>();
  double _raised = 0;

  /// The tracks the player chose by itself.
  String _autoSub = '', _autoAudio = '';

  /// The picture's size and frames, for the pill at the top.
  String badge = '';
  StreamSubscription<int?>? _size;
  /// One of [Pick.fit]'s choices, for what plays now.
  late String shape = app.prefs.get(Pick.fit);
  double subDelay = 0, audioDelay = 0;
  double _lastVolume = 100;

  void _drawn() {
    if (mounted) setState(() {});
  }

  Future<void> measure() async {
    final now = await tuning.pictureOf(player);
    final (sub, audio) = await tuning.chosenTracks(player);
    if (!mounted) return;
    setState(() {
      badge = now;
      _autoSub = sub;
      _autoAudio = audio;
    });
  }

  /// A phone lies down for the picture and hides its own bars.
  /// [after] keeps the phone as it stands until then.
  void enterHost({Future<void>? after}) {
    _size = player.stream.width.listen((_) => unawaited(measure()));
    AppWindow.full.addListener(_drawn);
    unawaited(measure());
    if (!Phone.device) return;
    unawaited(() async {
      if (after != null) await after;
      if (!mounted) return;
      await SystemChrome.setPreferredOrientations(
          const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      if (mounted) await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }());
  }

  void disposeHost() {
    if (Phone.device) {
      unawaited(PhoneScreen.stand());
      unawaited(PhoneScreen.restoreLight());
    }
    _hide?.cancel();
    focus.dispose();
    unawaited(_size?.cancel());
    AppWindow.full.removeListener(_drawn);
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
      padding: _subtitleRoom,
    );
  }

  EdgeInsets get _subtitleRoom => EdgeInsets.fromLTRB(
      24,
      0,
      24,
      switch (app.prefs.get(Pick.subPlace)) {
        'raised' => 130,
        'top' => (MediaQuery.sizeOf(context).height - 170).clamp(24.0, 4000.0),
        _ => _raised,
      });

  /// How high the controls reach now.
  double get _reach {
    if (!controls && panel == null) return 40;
    final phone = Phone.of(context);
    final h = panel == null ? (phone ? 140.0 : 230.0) : (phone ? 290.0 : 460.0);
    return h.clamp(40.0, MediaQuery.sizeOf(context).height * .75);
  }

  void holdControls() => _hide?.cancel();

  void wake() {
    if (!mounted) return;
    _hide?.cancel();
    if (!controls) setState(() => controls = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !side && panel == null) setState(() => controls = false);
    });
  }

  /// Fills the screen with the whole app; it stays so after the film, until the viewer ends it.
  Future<void> toggleFull() async {
    if (!Platform.isWindows) return;
    await AppWindow.toggle();
    if (mounted) focus.requestFocus();
  }

  /// Opens a panel under the bar, or closes it when it is the one open.
  void togglePanel(String? p) {
    setState(() {
      side = false;
      panel = panel == p ? null : p;
    });
    wake();
  }

  bool get _open => side || panel != null;

  /// Android's back button closes an open list before the player.
  Widget _backOnce(Widget child) => !Phone.device
      ? child
      : PopScope(
          canPop: !_open,
          onPopInvokedWithResult: (left, _) {
            if (!left) _close();
          },
          child: child);
  void _close() {
    setState(() {
      side = false;
      panel = null;
    });
    wake();
  }

  /// One step out at a time: the open list, then full screen, then the player.
  void escape() => _open
      ? _close()
      : full
          ? unawaited(toggleFull())
          : unawaited(Navigator.of(context).maybePop());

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

  /// The part of the screen the picture may use: all of it, or the largest part with the chosen shape.
  Size _room(Size all) {
    final parts = shape.split(':');
    if (parts.length != 2) return all;
    final want = double.parse(parts[0]) / double.parse(parts[1]);
    return all.width / all.height > want ? Size(all.height * want, all.height) : Size(all.width, all.width / want);
  }

  /// The picture with keyboard, wheel and mouse handling, and [layers] above it.
  Widget stage(
          {required VideoController video,
          required FocusOnKeyEventCallback onKey,
          required VoidCallback onTap,
          required bool shown,
          void Function(int seconds)? onJump,
          required List<Widget> layers}) {
    // Subtitles stand above the controls while those are on screen.
    final raised = _reach;
    if (raised != _raised) {
      _raised = raised;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _picture.currentState?.setSubtitleViewPadding(_subtitleRoom);
      });
    }
    return _backOnce(Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: focus,
          autofocus: true,
          onKeyEvent: onKey,
          child: Listener(
            onPointerSignal: (e) {
              // A list under the mouse takes the wheel first.
              if (e is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver
                    .register(e, (_) => volume(e.scrollDelta.dy > 0 ? -5 : 5));
              }
            },
            child: MouseRegion(
              cursor: shown ? MouseCursor.defer : SystemMouseCursors.none,
              onHover: (_) => wake(),
              child: Stack(fit: StackFit.expand, children: [
                LayoutBuilder(
                  builder: (_, box) => Center(
                    child: SizedBox.fromSize(
                      size: _room(box.biggest),
                      child: Video(
                          key: _picture,
                          controller: video,
                          controls: null,
                          fit: switch (shape) { 'contain' => BoxFit.contain, 'cover' => BoxFit.cover, _ => BoxFit.fill },
                          fill: Colors.black,
                          subtitleViewConfiguration: _subtitleLook),
                    ),
                  ),
                ),
                // Any screen for fingers, tablets too: a tap there only shows or hides the controls.
                if (Phone.device || Phone.of(context))
                  PhoneGestures(
                    onTap: () {
                      if (!controls) return wake();
                      _hide?.cancel();
                      setState(() {
                        controls = side = false;
                        panel = null;
                      });
                    },
                    onJump: onJump,
                    volume: () => player.state.volume,
                    setVolume: (v) => unawaited(player.setVolume(v)),
                  )
                else
                  GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _open ? _close : onTap,
                      onDoubleTap: () => unawaited(toggleFull())),
                ...layers,
              ]),
            ),
          ),
        ),
      ));
  }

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

  Widget playButton(double size) => StreamBuilder<bool>(
        stream: player.stream.playing,
        initialData: player.state.playing,
        builder: (_, s) {
          final on = s.data ?? false;
          return BarIcon.soft(on ? Icons.pause_rounded : Icons.play_arrow_rounded, on ? 'إيقاف' : 'تشغيل', () {
            unawaited(player.playOrPause());
            wake();
          }, size: size);
        },
      );

  /// Volume and full screen, the last of the tools. A phone has its own ways to both.
  List<Widget> windowTools() => [
        if (!Phone.of(context)) volumeControl(),
        if (Platform.isWindows)
          BarIcon.plain(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
              full ? 'صغّر الشاشة (F)' : 'ملء الشاشة (F)', () => unawaited(toggleFull())),
      ];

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

  /// Subtitles with everything that belongs to them, and the sound's language when there is a choice.
  List<Widget> trackTools({bool alwaysSubtitles = false}) {
    final audio = player.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subs = player.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    String name(String id, String? title, String? language) {
      final l = _languages[language?.toLowerCase().split('-').first] ?? language;
      return title == null ? l ?? 'مسار $id' : l == null || title.contains(l) ? title : '$l، $title';
    }

    final sub = player.state.track.subtitle.id, sound = player.state.track.audio.id;
    final subNow = sub == 'auto' ? _autoSub : sub, soundNow = sound == 'auto' ? _autoAudio : sound;
    if (subs.isEmpty && audio.length < 2 && !alwaysSubtitles) return const [];
    PopupMenuEntry<Object> heading(String text) => PopupMenuItem(
        enabled: false, height: 36, child: Text(text, style: const TextStyle(color: C.muted, fontSize: 13)));
    return [
      menu<Object>(
          Icons.subtitles_outlined,
          'الترجمة والصوت',
          () => [
                if (subs.isNotEmpty || alwaysSubtitles) ...[
                  heading('الترجمة'),
                  if (subs.isEmpty)
                    const PopupMenuItem(enabled: false, child: Text('ماكو ترجمة مرفقة'))
                  else
                    CheckedPopupMenuItem(
                        value: SubtitleTrack.no(), checked: subNow == 'no', child: const Text('بدون ترجمة')),
                  for (final t in subs)
                    CheckedPopupMenuItem(
                        value: t, checked: subNow == t.id, child: Text(name(t.id, t.title, t.language))),
                  if (wanted != null) const PopupMenuItem(value: 'find', child: Text('دوّر على ترجمة')),
                  if (delayKey != null)
                    const PopupMenuItem(value: 'delay', child: Text('تأخير الترجمة والصوت')),
                ],
                if (audio.length > 1) ...[
                  if (subs.isNotEmpty || alwaysSubtitles) const PopupMenuDivider(),
                  heading('لغة الصوت'),
                  for (final t in audio)
                    CheckedPopupMenuItem(
                        value: t, checked: soundNow == t.id, child: Text(name(t.id, t.title, t.language))),
                ],
              ],
          (v) => unawaited(switch (v) {
                final SubtitleTrack t => player.setSubtitleTrack(t),
                final AudioTrack t => player.setAudioTrack(t),
                'find' => _findSubtitle(),
                _ => _showDelays(),
              })),
    ];
  }

  Widget sizeTool() => menu<String>(
      Icons.aspect_ratio_rounded,
      'قياس الصورة',
      () => [
            for (final o in Pick.fit.options.entries)
              CheckedPopupMenuItem(value: o.key, checked: shape == o.key, child: Text(o.value)),
          ],
      (v) => setState(() => shape = v));
}

/// What files call the usual languages, in two letters or three.
const _languages = {
  'ar': 'العربية', 'ara': 'العربية', 'en': 'الإنكليزية', 'eng': 'الإنكليزية', 'fr': 'الفرنسية', 'fre': 'الفرنسية', //
  'fra': 'الفرنسية', 'tr': 'التركية', 'tur': 'التركية', 'ku': 'الكردية', 'kur': 'الكردية', 'fa': 'الفارسية',
  'per': 'الفارسية', 'fas': 'الفارسية', 'de': 'الألمانية', 'ger': 'الألمانية', 'deu': 'الألمانية', 'es': 'الإسبانية',
  'spa': 'الإسبانية', 'it': 'الإيطالية', 'ita': 'الإيطالية', 'hi': 'الهندية', 'hin': 'الهندية', 'ja': 'اليابانية',
  'jpn': 'اليابانية', 'ko': 'الكورية', 'kor': 'الكورية', 'ru': 'الروسية', 'rus': 'الروسية', 'zh': 'الصينية',
  'chi': 'الصينية', 'zho': 'الصينية', 'pt': 'البرتغالية', 'por': 'البرتغالية',
};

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
        // All the way around, with a little softness, so it reads over snow too.
        'outline' => [
            for (final (x, y) in const [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0), (0.0, -1.4), (0.0, 1.4), (-1.4, 0.0), (1.4, 0.0)])
              Shadow(offset: Offset(x * size / 26, y * size / 26)),
            Shadow(blurRadius: size / 6),
          ],
        _ => null,
      },
    );

/// The channels, over the end of the picture.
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
  const BarIcon(this.icon, this.tip, this.onTap, {super.key, this.size = 48}) : back = C.glass;

  /// For the middle of the picture: hardly covers it.
  const BarIcon.soft(this.icon, this.tip, this.onTap, {super.key, this.size = 58}) : back = const Color(0x660A0A0C);

  /// Only the drawing, with nothing behind it.
  const BarIcon.plain(this.icon, this.tip, this.onTap, {super.key, this.size = 48}) : back = Colors.transparent;
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final double size;
  final Color back;
  @override
  Widget build(BuildContext context) => Lift(
        radius: size,
        scale: 1.08,
        child: IconButton(
          tooltip: tip,
          style: IconButton.styleFrom(
            backgroundColor: back,
            foregroundColor: Colors.white,
            fixedSize: Size(size, size),
          ),
          iconSize: size * .54,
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
  Widget build(BuildContext context) => Row(
      mainAxisSize: MainAxisSize.min,
      // Grows to the right in every language, like the film's own bar.
      textDirection: TextDirection.ltr,
      children: [
        BarIcon.plain(value > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded,
            value > 0 ? 'كتم الصوت' : 'رجّع الصوت', onMute),
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
          width: 118,
          height: 48,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)),
            child: Slider(
              activeColor: Colors.white,
              inactiveColor: const Color(0x4DFFFFFF),
              semanticFormatterCallback: (v) => 'الصوت ${v.round()}',
              max: 100,
              value: value.clamp(0.0, 100.0),
              onChanged: onChanged),
          ),
          ),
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
          constraints: const BoxConstraints(minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 26),
            if (text != null) ...[
              const SizedBox(width: 8),
              Text(text!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      );
}
