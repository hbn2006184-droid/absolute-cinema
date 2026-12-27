import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'logo.dart';
import 'phone.dart';
import 'vod_chrome.dart' show clockOf;
import 'widgets.dart';

// What opens under the player's bar while the film goes on.

/// Cards side by side. The wheel moves them instead of the volume.
class PanelRow extends StatefulWidget {
  const PanelRow({super.key, required this.count, required this.width, required this.item, this.startAt = 0});
  final int count, startAt;
  final double width;
  final IndexedWidgetBuilder item;
  @override
  State<PanelRow> createState() => _PanelRowState();
}

class _PanelRowState extends State<PanelRow> {
  static const _gap = 14.0;
  late final _scroll =
      ScrollController(initialScrollOffset: (widget.startAt - 1).clamp(0, 1 << 20) * (widget.width + _gap));

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final p = _scroll.position;
      final by = e.scrollDelta.dy != 0 ? e.scrollDelta.dy : -e.scrollDelta.dx;
      p.jumpTo((p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final cut = MediaQuery.paddingOf(context);
    final side = Phone.of(context) ? 18.0 : 32.0;
    return Listener(
      onPointerSignal: _wheel,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.fromLTRB(side + cut.left, 6, side + cut.right, 6),
        itemCount: widget.count,
        separatorBuilder: (_, __) => const SizedBox(width: _gap),
        itemBuilder: (c, i) => SizedBox(width: widget.width, child: widget.item(c, i)),
      ),
    );
  }
}

EdgeInsets _sides(BuildContext context) {
  final cut = MediaQuery.paddingOf(context);
  final side = Phone.of(context) ? 18.0 : 32.0;
  return EdgeInsets.fromLTRB(side + cut.left, 4, side + cut.right, 4);
}

class InfoPanel extends StatelessWidget {
  const InfoPanel({super.key, required this.title, required this.details, this.episode});
  final Title title;
  final Details? details;
  final Episode? episode;
  @override
  Widget build(BuildContext context) {
    final d = details;
    if (d == null) return const Center(child: Loading(width: 48));
    final e = episode;
    final plot = e != null && e.plot.isNotEmpty ? e.plot : d.plot;
    final makers = [for (final p in d.crew) p.name].take(3).join('، ');
    return SingleChildScrollView(
      padding: _sides(context),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e == null || e.title.isEmpty ? title.name : e.title,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TitleFacts(title: title, details: d),
            if (plot.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(plot, style: const TextStyle(fontSize: 15, height: 1.8)),
            ],
            if (makers.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(title.kind == TitleKind.movie ? 'إخراج: $makers' : 'صنّاع المسلسل: $makers',
                  style: const TextStyle(color: C.muted)),
            ],
          ]),
        ),
      ),
    );
  }
}

class EpisodesPanel extends StatefulWidget {
  const EpisodesPanel(
      {super.key, required this.title, required this.episodes, required this.now, required this.picture, required this.onPick});
  final Title title;
  final List<Episode> episodes;
  final int now;

  /// For episodes that have no picture of their own.
  final String picture;
  final void Function(int) onPick;
  @override
  State<EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends State<EpisodesPanel> {
  late int _season = widget.episodes[widget.now].season;

  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    final s = AppScope.of(context);
    final seasons = {for (final e in widget.episodes) e.season}.toList()..sort();
    final list = [
      for (final (i, e) in widget.episodes.indexed)
        if (e.season == _season) i,
    ];
    final width = phone ? 150.0 : 216.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (seasons.length > 1)
        SizedBox(
          height: phone ? 36 : 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: _sides(context).copyWith(top: 0, bottom: 0), children: [
            for (final n in seasons)
              TextButton(
                onPressed: () => setState(() => _season = n),
                style: TextButton.styleFrom(
                    foregroundColor: n == _season ? Colors.white : C.muted,
                    padding: const EdgeInsets.symmetric(horizontal: 12)),
                child: Text(n == 0 ? 'حلقات خاصة' : 'الموسم $n',
                    style: TextStyle(fontFamily: 'Alexandria', fontWeight: n == _season ? FontWeight.w700 : FontWeight.w500)),
              ),
          ]),
        ),
      Expanded(
        child: PanelRow(
          key: ValueKey(_season),
          count: list.length,
          width: width,
          startAt: list.contains(widget.now) ? list.indexOf(widget.now) : 0,
          item: (_, i) {
            final e = widget.episodes[list[i]];
            final on = list[i] == widget.now;
            final p = s.progressOf(TitleKind.series, e.id);
            return Semantics(
              button: true,
              selected: on,
              label: 'الحلقة ${e.number}',
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: on ? null : () => widget.onPick(list[i]),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Container(
                      width: width,
                      foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: on ? Border.all(color: Colors.white, width: 3) : null),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Stack(fit: StackFit.expand, children: [
                          Art(e.image.isNotEmpty ? e.image : widget.picture, cacheWidth: 400),
                          if (s.episodeSeen(widget.title, e))
                            const PositionedDirectional(top: 7, start: 7, child: SeenMark(size: 24)),
                          if (p != null && p.resumable)
                            Align(
                                alignment: Alignment.bottomCenter,
                                child: LinearProgressIndicator(
                                    value: p.fraction, minHeight: 4, backgroundColor: const Color(0x99000000))),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(e.title.isEmpty ? 'الحلقة ${e.number}' : '${e.number}. ${e.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: phone ? 12 : 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class PeoplePanel extends StatelessWidget {
  const PeoplePanel({super.key, required this.people, required this.onPick});
  final List<Person> people;
  final void Function(Person) onPick;
  @override
  Widget build(BuildContext context) {
    final size = peopleSize(context);
    return PanelRow(
        count: people.length,
        width: size.width,
        item: (_, i) => PersonCard(people[i], onTap: () => onPick(people[i])));
  }
}

class SimilarPanel extends StatelessWidget {
  const SimilarPanel({super.key, required this.titles, required this.onPick});
  final List<Title> titles;
  final void Function(Title) onPick;
  @override
  Widget build(BuildContext context) {
    final width = Phone.of(context) ? 104.0 : 142.0;
    return PanelRow(
      count: titles.length,
      width: width,
      item: (_, i) => Align(
          alignment: Alignment.topCenter,
          child: SizedBox(height: width * 1.5, child: PosterCard(titles[i], onTap: () => onPick(titles[i])))),
    );
  }
}

/// Choices such as the picture's quality or the copy of a film.
class ChoicePanel extends StatelessWidget {
  const ChoicePanel({super.key, required this.options, required this.now, required this.onPick});
  final List<String> options;
  final int now;
  final void Function(int) onPick;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: _sides(context),
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, o) in options.indexed) Choice(o, on: i == now, onTap: () => onPick(i)),
        ]),
      );
}

/// What a channel shows now and after.
class GuidePanel extends StatelessWidget {
  const GuidePanel({super.key, required this.guide, required this.now});

  /// Null until the source has answered.
  final List<Programme>? guide;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final list = guide;
    if (list == null) return const Center(child: Loading(width: 48));
    if (list.isEmpty) {
      return const Center(child: Text('ماكو جدول لهاي القناة باشتراكك', style: TextStyle(color: C.muted, fontSize: 16)));
    }
    return PanelRow(
      count: list.length,
      width: Phone.of(context) ? 200 : 260,
      item: (_, i) {
        final p = list[i];
        final on = !p.start.isAfter(now);
        return Align(
          alignment: Alignment.topCenter,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: on ? const Color(0x33FFFFFF) : const Color(0x1AFFFFFF), borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(on ? 'هسه، لحد ${clockOf(p.end)}' : 'الساعة ${clockOf(p.start)}',
                  style: const TextStyle(color: C.muted, fontSize: 14)),
              const SizedBox(height: 6),
              Text(p.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w600)),
            ]),
          ),
        );
      },
    );
  }
}

/// The name above the bar: its own artwork when there is one.
class PlayingName extends StatelessWidget {
  const PlayingName({super.key, required this.name, this.logo = '', this.under = '', this.mark});
  final String name, logo, under;

  /// Stands before the name, as a channel's logo does.
  final Widget? mark;
  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    final words = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (logo.isNotEmpty)
        Semantics(
          label: name,
          child: SizedBox(
              height: phone ? 46 : 84,
              width: phone ? 190 : 320,
              child: Art(logo, fit: BoxFit.contain, cacheWidth: 640, align: Alignment.bottomRight)),
        )
      else
        Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: phone ? 20 : 32, height: 1.4, fontWeight: FontWeight.w700)),
      if (under.isNotEmpty) ...[
        SizedBox(height: phone ? 1 : 5),
        Text(under,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: phone ? 12 : 16, color: const Color(0xFFDDD9D5))),
      ],
    ]);
    return mark == null
        ? words
        : Row(children: [mark!, SizedBox(width: phone ? 10 : 16), Expanded(child: words)]);
  }
}
