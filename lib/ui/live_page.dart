import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:media_kit_video/media_kit_video.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/playback.dart';
import '../state/prefs.dart';
import 'logo.dart';
import 'open.dart';
import 'phone.dart';
import 'side_list.dart';
import 'widgets.dart';

class LivePage extends StatefulWidget {
  const LivePage({super.key});

  /// Tests put a picture here, since they have nothing to play.
  static Widget? pretend;
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  Timer? _typing;
  bool _table = false;

  /// The channel playing beside the list, on a wide window.
  Playback? _play;

  @override
  void dispose() {
    _typing?.cancel();
    _play?.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _typing?.cancel();
    final s = AppScope.read(context);
    _typing = Timer(const Duration(milliseconds: 220), () => s.search(text));
  }

  void _pick(List<ChannelGroup> list, int i, {required bool beside}) {
    final play = _play;
    if (!beside) {
      // Only one connection: the small picture stops before the full one starts.
      setState(() => _play = null);
      play?.dispose();
      unawaited(openChannel(context, list, i));
    } else if (play != null && play.opened && play.group.key == list[i].key) {
      unawaited(_enlarge(list, i));
    } else {
      final next = play ?? Playback(AppScope.read(context));
      if (play == null) setState(() => _play = next);
      unawaited(next.openGroup(list[i]));
    }
  }

  void _stop() {
    final play = _play;
    setState(() => _play = null);
    play?.dispose();
  }

  Future<void> _enlarge(List<ChannelGroup> list, int i) async {
    await openChannel(context, list, i, playing: _play);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.visible;
    return SideLayout(
      title: 'مباشر',
      selected: s.category,
      items: [
        if (s.prefs.on(Flag.liveAll)) const Category(allCategory, 'كل القنوات'),
        const Category(favoritesCategory, 'المفضلة'),
        if (s.prefs.on(Flag.liveRecents)) const Category(recentsCategory, 'شوهد مؤخراً'),
        ...s.categories,
      ],
      onSelect: s.selectCategory,
      child: LayoutBuilder(builder: (context, box) {
        if (Phone.of(context)) {
          return Column(children: [
            if (LivePage.pretend != null) LivePage.pretend!,
            if (_play case final p?) _Above(play: p, list: list, onEnlarge: _enlarge, onClose: _stop),
            Expanded(child: _channels(s, list, beside: true)),
          ]);
        }
        final beside = box.maxWidth >= 860;
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _channels(s, list, beside: beside)),
          if (beside)
            SizedBox(
              width: (box.maxWidth * .4).clamp(360.0, 620.0),
              child: _Beside(play: _play, list: list, onEnlarge: _enlarge),
            ),
        ]);
      }),
    );
  }

  Widget _channels(AppState s, List<ChannelGroup> list, {required bool beside}) => Column(children: [
        Padding(
          padding: Phone.of(context)
              ? EdgeInsets.fromLTRB(padOf(context), 4, padOf(context), 8)
              : const EdgeInsets.fromLTRB(28, 0, 28, 12),
          child: Row(children: [
            // The timetable needs a wide screen; on a phone each channel already says what is on.
            if (!Phone.of(context)) ...[
              Choice('قائمة', on: !_table, onTap: () => setState(() => _table = false)),
              const SizedBox(width: 8),
              Choice('جدول البرامج', on: _table, onTap: () => setState(() => _table = true)),
              const SizedBox(width: 16),
            ],
            Expanded(
              child: TextField(
                onChanged: _onSearch,
                decoration: const InputDecoration(
                    hintText: 'ابحث عن قناة', prefixIcon: Icon(Icons.search, color: C.muted), isDense: true),
              ),
            ),
          ]),
        ),
        Expanded(child: list.isEmpty ? _empty(s) : _list(s, list, beside: beside)),
      ]);

  Widget _empty(AppState s) => s.groups.isEmpty
      ? LibraryStatus(state: s)
      : Center(
          child: Text(
            s.query.trim().isNotEmpty
                ? 'ماكو قناة بهذا الاسم هنا'
                : s.category == favoritesCategory
                    ? 'اضغط القلب على أي قناة حتى تطلع هنا'
                    : 'ماكو قنوات هنا بعد',
            style: const TextStyle(color: C.muted),
          ),
        );

  Widget _list(AppState s, List<ChannelGroup> list, {required bool beside}) => ListenableBuilder(
        listenable: _play ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) {
          final on = (_play?.opened ?? false) ? _play!.group.key : null;
          return ListView.builder(
            key: ValueKey((s.category, _table)),
            padding: Phone.of(context)
                ? EdgeInsets.fromLTRB(padOf(context), 2, padOf(context), 24 + tabsOf(context))
                : const EdgeInsets.fromLTRB(28, 6, 28, 32),
            itemExtent: Phone.of(context) ? 74 : 84,
            itemCount: list.length,
            itemBuilder: (context, i) => _ChannelRow(
              key: ValueKey(list[i].key),
              group: list[i],
              on: list[i].key == on,
              table: _table,
              favorite: s.favorites.contains(list[i].key),
              onOpen: () => _pick(list, i, beside: beside),
              onFavorite: () => s.toggleFavorite(list[i]),
            ),
          );
        },
      );
}

String clockOf(DateTime t) => '${t.hour}:${'${t.minute}'.padLeft(2, '0')}';

class _ChannelRow extends StatelessWidget {
  const _ChannelRow(
      {super.key,
      required this.group,
      required this.on,
      required this.table,
      required this.favorite,
      required this.onOpen,
      required this.onFavorite});
  final ChannelGroup group;
  final bool on, table, favorite;
  final VoidCallback onOpen, onFavorite;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: on ? C.red : C.panel,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 6, 8),
              child: GuideOf(
                group: group,
                builder: (context, guide) => Row(children: [
                  ChannelLogo(group, size: 46),
                  const SizedBox(width: 16),
                  if (table) ...[
                    SizedBox(
                        width: 150,
                        child: Text(group.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700))),
                    ..._timeline(guide),
                  ] else
                    Expanded(child: _now(guide)),
                  IconButton(
                    tooltip: favorite ? 'شيل من المفضلة' : 'أضف للمفضلة',
                    onPressed: onFavorite,
                    icon: Icon(favorite ? Icons.favorite : Icons.favorite_border,
                        size: 22, color: favorite && !on ? C.bright : Colors.white),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _now(List<Programme>? guide) {
    final now = guide?.firstOrNull;
    final soft = on ? const Color(0xFFF3D9DB) : C.muted;
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(group.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      if (now == null)
        Text(group.variants.map((v) => v.quality.label).toSet().join('  '), style: TextStyle(fontSize: 13, color: soft))
      else ...[
        Text(now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: soft)),
        const SizedBox(height: 5),
        LinearProgressIndicator(
            value: now.progress(DateTime.now()),
            minHeight: 3,
            color: on ? Colors.white : C.bright,
            backgroundColor: on ? const Color(0x55FFFFFF) : C.line),
      ],
    ]);
  }

  List<Widget> _timeline(List<Programme>? guide) {
    final list = (guide ?? const <Programme>[]).take(4).toList();
    final now = DateTime.now();
    if (list.isEmpty) {
      return [
        Expanded(
            child: Text(guide == null ? '' : 'ماكو جدول لهذه القناة',
                style: TextStyle(color: on ? Colors.white : C.muted))),
      ];
    }
    return [
      for (final (i, p) in list.indexed)
        Expanded(
          // Width follows the length, within limits that keep the text readable.
          flex: p.end.difference(i == 0 ? now : p.start).inMinutes.clamp(25, 120),
          child: Container(
            margin: const EdgeInsetsDirectional.only(start: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: AlignmentDirectional.centerStart,
            decoration: BoxDecoration(
                color: i == 0 ? C.raised : const Color(0xFF1F1F23), borderRadius: BorderRadius.circular(8)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i == 0 ? 'هسه، لحد ${clockOf(p.end)}' : clockOf(p.start),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
              Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
    ];
  }
}

/// The small picture with what is on now and next.
class _Beside extends StatelessWidget {
  const _Beside({required this.play, required this.list, required this.onEnlarge});
  final Playback? play;
  final List<ChannelGroup> list;
  final Future<void> Function(List<ChannelGroup>, int) onEnlarge;

  @override
  Widget build(BuildContext context) {
    final p = play;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(4, 0, padOf(context), 32),
      child: p == null
          ? Column(children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14)),
                  child: const Column(mainAxisSize: MainAxisSize.min, children: [
                    Logo(width: 76, faint: true, on: C.panel),
                    SizedBox(height: 18),
                    Text('اضغط على قناة حتى تشتغل هنا', style: TextStyle(color: C.muted)),
                  ]),
                ),
              ),
            ])
          : ListenableBuilder(listenable: p, builder: (context, _) => p.opened ? _playing(context, p) : const SizedBox()),
    );
  }

  Widget _playing(BuildContext context, Playback p) {
    final s = AppScope.of(context);
    final g = p.group;
    final at = list.indexWhere((x) => x.key == g.key);
    void enlarge() => unawaited(at < 0 ? onEnlarge([g], 0) : onEnlarge(list, at));
    final fav = s.favorites.contains(g.key);
    return ListView(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: GestureDetector(
            onTap: enlarge,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Stack(fit: StackFit.expand, children: [
                Video(controller: p.video, controls: null),
                if (p.status == PlaybackStatus.failed)
                  const ColoredBox(color: Colors.black, child: Center(child: Text('القناة ما تشتغل هسه')))
                else if (p.status != PlaybackStatus.playing)
                  const Center(child: Loading(width: 56)),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 18),
      Text(g.name, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        p.status == PlaybackStatus.failed
            ? Btn('جرب مرة ثانية', () => unawaited(p.retry()), height: 46)
            : Btn('كبّر', enlarge, icon: Icons.fullscreen_rounded, height: 46),
        RoundButton(fav ? Icons.favorite : Icons.favorite_border, fav ? 'شيل من المفضلة' : 'أضف للمفضلة',
            () => s.toggleFavorite(g),
            color: C.raised),
        if (g.variants.length > 1)
          DropPill<int>(
            name: 'الجودة',
            value: p.auto ? -1 : g.variants.indexOf(p.current),
            options: {-1: 'تلقائي', for (final (i, v) in g.variants.indexed) i: '${v.quality.label}  ${v.channel.name}'},
            onPick: (i) => unawaited(p.choose(i < 0 ? null : g.variants[i])),
          ),
      ]),
      const SizedBox(height: 22),
      GuideOf(
        group: g,
        builder: (context, guide) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, x) in (guide ?? const <Programme>[]).take(5).indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                    width: 64,
                    child: Text(i == 0 ? 'هسه' : clockOf(x.start),
                        style: TextStyle(color: i == 0 ? C.redText : C.muted, fontWeight: FontWeight.w600))),
                Expanded(child: Text(x.title, style: TextStyle(fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400))),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

/// The channel playing above the list on a phone. A tap turns it full screen.
class _Above extends StatelessWidget {
  const _Above({required this.play, required this.list, required this.onEnlarge, required this.onClose});
  final Playback play;
  final List<ChannelGroup> list;
  final Future<void> Function(List<ChannelGroup>, int) onEnlarge;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: play,
        builder: (context, _) {
          if (!play.opened) return const SizedBox.shrink();
          final g = play.group;
          final at = list.indexWhere((x) => x.key == g.key);
          return LiveFrame(
            name: g.name,
            onEnlarge: () => unawaited(at < 0 ? onEnlarge([g], 0) : onEnlarge(list, at)),
            onClose: onClose,
            picture: switch (play.status) {
              PlaybackStatus.failed => const Center(child: Text('القناة ما تشتغل هسه')),
              _ => Stack(fit: StackFit.expand, children: [
                  Video(controller: play.video, controls: null),
                  if (play.status != PlaybackStatus.playing) const Center(child: Loading(width: 48)),
                ]),
            },
          );
        },
      );
}

/// The frame around the small live picture. Holds no player, so it can be drawn on its own.
class LiveFrame extends StatelessWidget {
  const LiveFrame({super.key, required this.name, required this.picture, required this.onEnlarge, required this.onClose});
  final String name;
  final Widget picture;
  final VoidCallback onEnlarge, onClose;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(padOf(context), 2, padOf(context), 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: C.panel,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                  onTap: onEnlarge,
                  child: AspectRatio(aspectRatio: 16 / 9, child: ColoredBox(color: Colors.black, child: picture))),
              Row(children: [
                const SizedBox(width: 14),
                Tag.text('مباشر'),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                IconButton(tooltip: 'ملء الشاشة', onPressed: onEnlarge, icon: const Icon(Icons.fullscreen_rounded)),
                IconButton(tooltip: 'إغلاق', onPressed: onClose, icon: const Icon(Icons.close_rounded)),
              ]),
            ]),
          ),
        ),
      );
}
