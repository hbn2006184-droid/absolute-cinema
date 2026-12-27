import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import 'arrange_dialogs.dart';
import 'motion.dart';
import 'open.dart';
import 'pick_dialog.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onSection});

  /// Opens the movies or series page.
  final void Function(TitleKind) onSection;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.groups.isEmpty && s.movies.titles.isEmpty && s.series.titles.isEmpty) return LibraryStatus(state: s);
    final hero = s.prefs.on(Flag.hero) ? s.heroTitles : const <Title>[];
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      if (hero.isNotEmpty) HeroBanner(titles: hero) else const SizedBox(height: 100),
      const SizedBox(height: 14),
      for (final r in s.rowOrder)
        if (!s.hiddenRows.contains(r)) _row(context, s, r) ?? const SizedBox.shrink(),
      Center(child: Btn('تخصيص الرئيسية', () => showRowSettings(context), icon: Icons.tune_rounded, tone: Tone.quiet)),
    ]);
  }

  Widget? _posters(BuildContext context, String title, List<Title> list,
      {String? subtitle, VoidCallback? onMore, String? badge, bool ranked = false}) {
    if (list.isEmpty) return null;
    final w = posterWidth(context);
    return Shelf(
      title: title,
      subtitle: subtitle,
      onMore: onMore,
      height: w * 1.5,
      itemWidth: ranked ? w + 76 : w,
      count: list.length,
      item: (c, i) =>
          PosterCard(list[i], rank: ranked ? i + 1 : null, badge: badge, onTap: () => openTitle(c, list[i])),
    );
  }

  Widget? _channels(String title, List<ChannelGroup> list) => list.isEmpty
      ? null
      : Shelf(
          title: title,
          height: 148,
          itemWidth: 262,
          count: list.length,
          item: (c, i) => ChannelTile(list[i], onTap: () => unawaited(openChannel(c, list, i))),
        );

  Widget? _ranking(BuildContext context, AppState s, TitleKind k, HomeRow r) {
    final shelf = s.shelf(k);
    var trending = shelf.trending;
    if (s.prefs.on(Flag.onlyMine)) trending = trending.where((t) => t.available).toList();
    // Without TMDB there is no trending list, so the row says what it really shows.
    final name =
        trending.isNotEmpty ? r.label : (k == TitleKind.movie ? 'أفلام بأعلى تقييم' : 'مسلسلات بأعلى تقييم');
    return _posters(context, name, (trending.isNotEmpty ? trending : shelf.top).take(20).toList(),
        ranked: s.prefs.on(Flag.ranks));
  }

  Widget? _row(BuildContext context, AppState s, HomeRow r) {
    switch (r) {
      case HomeRow.resume:
        final items = s.resumeItems;
        return items.isEmpty ? null : ResumeShelf(items: items);
      case HomeRow.pick:
        return s.movies.titles.isEmpty && s.series.titles.isEmpty ? null : const _PickCard();
      case HomeRow.tv:
        return _channels(r.label, s.favoriteGroups);
      case HomeRow.newEpisodes:
        return _posters(context, r.label, s.newEpisodes, badge: 'جديد');
      case HomeRow.followed:
        return _posters(context, r.label, s.fromFollowed.take(30).toList(), badge: 'جديد');
      case HomeRow.friends:
        final list = s.letterboxd.recent(onlyMine: s.prefs.on(Flag.onlyMine));
        if (list.isEmpty) return null;
        final w = posterWidth(context);
        return Shelf(
          title: r.label,
          subtitle: 'من Letterboxd',
          height: w * 1.5 + 34,
          itemWidth: w,
          count: list.length,
          item: (c, i) {
            final (t, who) = list[i];
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PosterCard(t, onTap: () => openTitle(c, t)),
              const Spacer(),
              Row(children: [
                Flexible(
                    child: Text(who.length == 1 ? who.first.$1.shown : '${who.first.$1.shown} و${who.length - 1} وياه',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                const SizedBox(width: 8),
                Text(stars(who.first.$2.rating),
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 14, color: Color(0xFFF2C230), fontWeight: FontWeight.w700)),
              ]),
            ]);
          },
        );
      case HomeRow.recentChannels:
        return _channels(r.label, s.recentGroups);
      case HomeRow.myList:
        return _posters(context, r.label, s.myTitles);
      case HomeRow.topMovies:
        return _ranking(context, s, TitleKind.movie, r);
      case HomeRow.topSeries:
        return _ranking(context, s, TitleKind.series, r);
      case HomeRow.recommended:
        return _posters(context, r.label, s.recommended, subtitle: 'على أساس اللي شفته وحفظته');
      case HomeRow.newMovies:
        return _posters(context, r.label, s.movies.newest.take(30).toList(),
            onMore: () => onSection(TitleKind.movie));
      case HomeRow.newSeries:
        return _posters(context, r.label, s.series.newest.take(30).toList(),
            onMore: () => onSection(TitleKind.series));
      case HomeRow.newChannels:
        return _channels(r.label, s.newChannels);
    }
  }
}

class ResumeShelf extends StatelessWidget {
  const ResumeShelf({super.key, required this.items, this.inset = pagePad});
  final List<(Title, Progress)> items;
  final double inset;
  @override
  Widget build(BuildContext context) => Shelf(
        title: HomeRow.resume.label,
        inset: inset,
        height: 182,
        itemWidth: 322,
        count: items.length,
        item: (c, i) {
          final (t, p) = items[i];
          final direct = AppScope.read(c).prefs.on(Flag.oneTap);
          return ResumeCard(
              title: t,
              progress: p,
              onTap: () => direct ? unawaited(resume(c, t, p)) : openTitle(c, t),
              onForget: () => AppScope.read(c).forget(t));
        },
      );
}

class _PickCard extends StatelessWidget {
  const _PickCard();
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(pagePad, 4, pagePad, 40),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
        child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 24,
            runSpacing: 14,
            children: [
              const Text('شنو أشوف؟', style: heading),
              Wrap(spacing: 10, runSpacing: 10, children: [
                Btn('اختارلي', () => showPickForMe(context), height: 44),
                for (final g in PickForMe.moods.nonNulls.take(6))
                  Choice(g.name, on: false, onTap: () => showPickForMe(context, mood: g)),
              ]),
            ]),
      );
}

/// The large banner. Moves on by itself every few seconds unless the mouse is on it.
class HeroBanner extends StatefulWidget {
  const HeroBanner({super.key, required this.titles});
  final List<Title> titles;
  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  int _at = 0;
  bool _hold = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (_hold || !mounted || MediaQuery.disableAnimationsOf(context)) return;
      if (ModalRoute.of(context)?.isCurrent ?? true) _go(1);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _go(int by) => setState(() => _at = (_at + by) % widget.titles.length);

  @override
  Widget build(BuildContext context) {
    final at = _at % widget.titles.length;
    final t = widget.titles[at];
    final h = (MediaQuery.sizeOf(context).height * .68).clamp(440.0, 860.0);
    return MouseRegion(
      onEnter: (_) => _hold = true,
      onExit: (_) => _hold = false,
      child: SizedBox(
        height: h,
        child: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: motion(context, 500),
            child: FutureBuilder<Details>(
              key: ValueKey(t.key),
              future: AppScope.read(context).details(t),
              builder: (context, snap) => _slide(context, t, snap.data ?? const Details()),
            ),
          ),
          PositionedDirectional(
            end: pagePad - 8,
            bottom: 44,
            child: Row(children: [
              for (var i = 0; i < widget.titles.length; i++)
                Tooltip(
                  message: widget.titles[i].name,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _at = i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
                      child: AnimatedContainer(
                        duration: motion(context, 250),
                        width: i == at ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: i == at ? C.text : const Color(0xFF77747A), borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _slide(BuildContext context, Title t, Details d) {
    final s = AppScope.of(context);
    final p = s.lastProgress(t);
    final going = p != null && (p.resumable || p.upNext);
    return Stack(fit: StackFit.expand, children: [
      BackPicture(title: t, details: d),
      PositionedDirectional(
        start: pagePad,
        bottom: 44,
        width: (MediaQuery.sizeOf(context).width - 2 * pagePad).clamp(0.0, 640.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TitleName(title: t, details: d),
          const SizedBox(height: 12),
          TitleFacts(title: t, details: d),
          if (d.plot.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(d.plot,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, height: 1.75)),
          ],
          const SizedBox(height: 20),
          Wrap(spacing: 14, runSpacing: 10, children: [
            Btn(going ? 'كمّل، ${timeLeft(p)}' : 'شوف هسه', () => unawaited(playTitle(context, t)),
                icon: Icons.play_arrow_rounded, height: 54),
            Btn('التفاصيل', () => openTitle(context, t), tone: Tone.quiet, height: 54),
            RoundButton(s.inMyList(t) ? Icons.check_rounded : Icons.add_rounded,
                s.inMyList(t) ? 'شيل من قائمتي' : 'أضف لقائمتي', () => s.toggleMyList(t),
                color: C.raised, size: 54),
          ]),
        ]),
      ),
    ]);
  }
}

/// The name as its own artwork when there is one, otherwise in large type.
class TitleName extends StatelessWidget {
  const TitleName({super.key, required this.title, required this.details});
  final Title title;
  final Details details;
  @override
  Widget build(BuildContext context) => details.logo.isNotEmpty
      ? Semantics(
          label: title.name,
          child: SizedBox(
              height: 124,
              width: 440,
              child: Art(details.logo, fit: BoxFit.contain, cacheWidth: 500, align: Alignment.bottomRight)),
        )
      : Text(title.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 52, height: 1.3, fontWeight: FontWeight.w700));
}

/// The wide picture of a title, darkened where the words stand.
class BackPicture extends StatelessWidget {
  const BackPicture({super.key, required this.title, required this.details});
  final Title title;
  final Details details;
  @override
  Widget build(BuildContext context) {
    final wide = details.backdrop.isNotEmpty;
    final poster = details.poster.isNotEmpty ? details.poster : title.poster;
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: C.bg),
      if (wide)
        Art(details.backdrop, cacheWidth: 1600, align: const Alignment(0, -.6))
      else if (poster.isNotEmpty) ...[
        // Without a wide picture the poster stands whole, over a blur of itself.
        ClipRect(
          child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40), child: Opacity(opacity: .5, child: Art(poster))),
        ),
        PositionedDirectional(
          end: 120,
          top: 104,
          bottom: 96,
          child: AspectRatio(
              aspectRatio: 2 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Art(poster))),
        ),
      ],
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              stops: [0, .62],
              colors: [Color(0xE00A0A0C), C.clear]),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.bottomCenter, end: Alignment.topCenter, stops: [0, .4, .7], colors: [C.bg, Color(0x660A0A0C), C.clear]),
        ),
      ),
    ]);
  }
}
