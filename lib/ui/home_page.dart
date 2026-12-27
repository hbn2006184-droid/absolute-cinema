import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'pick_dialog.dart';
import 'settings_dialog.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onSection});

  /// Opens the movies or series page.
  final void Function(TitleKind) onSection;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.groups.isEmpty && s.movies.titles.isEmpty && s.series.titles.isEmpty) return LibraryStatus(state: s);
    final hero = s.heroTitles;
    return ListView(padding: const EdgeInsets.only(bottom: 40), children: [
      if (hero.isNotEmpty) Banner8(titles: hero) else const SizedBox(height: 100),
      for (final r in s.rowOrder)
        if (!s.hiddenRows.contains(r)) _row(context, s, r) ?? const SizedBox.shrink(),
      Center(
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              foregroundColor: C.text, minimumSize: const Size(0, 48), side: const BorderSide(color: C.raised)),
          onPressed: () => showRowSettings(context),
          icon: const Icon(Icons.tune),
          label: const Text('تخصيص الرئيسية'),
        ),
      ),
    ]);
  }

  Widget? _posters(String title, List<Title> list,
          {String? subtitle, VoidCallback? onMore, String? badge, bool ranked = false}) =>
      list.isEmpty
          ? null
          : Shelf(
              title: title,
              subtitle: subtitle,
              onMore: onMore,
              height: 234,
              itemWidth: ranked ? 220 : 156,
              count: list.length,
              item: (c, i) => PosterCard(list[i],
                  rank: ranked ? i + 1 : null, badge: badge, onTap: () => openTitle(c, list[i])),
            );

  Widget? _channels(String title, List<ChannelGroup> list) => list.isEmpty
      ? null
      : Shelf(
          title: title,
          height: 136,
          itemWidth: 216,
          count: list.length,
          item: (c, i) => ChannelTile(list[i], onTap: () => openChannel(c, list, i)),
        );

  Widget? _ranking(AppState s, TitleKind k, HomeRow r) {
    final shelf = s.shelf(k);
    final trending = shelf.trending.isNotEmpty;
    // Without TMDB there is no trending list, so the row says what it really shows.
    final name = trending ? r.label : (k == TitleKind.movie ? 'أفلام بأعلى تقييم' : 'مسلسلات بأعلى تقييم');
    return _posters(name, (trending ? shelf.trending : shelf.top).take(20).toList(), ranked: true);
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
        return _posters(r.label, s.newEpisodes, subtitle: 'مسلسلات تتابعها نزل بيها جديد', badge: 'جديد');
      case HomeRow.recentChannels:
        return _channels(r.label, s.recentGroups);
      case HomeRow.myList:
        return _posters(r.label, s.myTitles);
      case HomeRow.topMovies:
        return _ranking(s, TitleKind.movie, r);
      case HomeRow.topSeries:
        return _ranking(s, TitleKind.series, r);
      case HomeRow.recommended:
        return _posters(r.label, s.recommended, subtitle: 'على أساس اللي شفته وحفظته');
      case HomeRow.newMovies:
        return _posters(r.label, s.movies.newest.take(30).toList(), onMore: () => onSection(TitleKind.movie));
      case HomeRow.newSeries:
        return _posters(r.label, s.series.newest.take(30).toList(), onMore: () => onSection(TitleKind.series));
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
        height: 178,
        itemWidth: 300,
        count: items.length,
        item: (c, i) => ResumeCard(
            title: items[i].$1,
            progress: items[i].$2,
            onTap: () => unawaited(resume(c, items[i].$1, items[i].$2)),
            onForget: () => AppScope.read(c).forget(items[i].$1)),
      );
}

class _PickCard extends StatelessWidget {
  const _PickCard();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(pagePad, 0, pagePad, 34),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Tappable(
              label: 'شنو أشوف؟',
              radius: 18,
              onTap: () => showPickForMe(context),
              child: Container(
                color: C.panel,
                padding: const EdgeInsets.all(22),
                child: Row(children: [
                  Icon(Icons.casino_outlined, size: 44, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 20),
                  const Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('شنو أشوف؟', style: heading),
                          SizedBox(height: 6),
                          Text('اختار مزاجك ونقترحلك واحد واحد', style: TextStyle(color: C.muted)),
                        ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// The large banner. Moves on by itself every few seconds unless the mouse is on it.
class Banner8 extends StatefulWidget {
  const Banner8({super.key, required this.titles});
  final List<Title> titles;
  @override
  State<Banner8> createState() => _Banner8State();
}

class _Banner8State extends State<Banner8> {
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
    final h = (MediaQuery.sizeOf(context).height * .72).clamp(460.0, 760.0);
    return MouseRegion(
      onEnter: (_) => _hold = true,
      onExit: (_) => _hold = false,
      child: SizedBox(
        height: h,
        child: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 500),
            child: FutureBuilder<Details>(
              key: ValueKey(t.key),
              future: AppScope.read(context).details(t),
              builder: (context, snap) => _slide(context, t, snap.data ?? const Details(), h),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < widget.titles.length; i++)
                  IconButton(
                    tooltip: widget.titles[i].name,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    onPressed: () => setState(() => _at = i),
                    icon: Icon(Icons.circle, size: i == at ? 11 : 7, color: i == at ? C.text : C.muted),
                  ),
              ]),
            ),
          ),
          PositionedDirectional(
              start: 18, top: h / 2, child: RoundButton(Icons.arrow_back_ios_new, 'السابق', () => _go(-1))),
          PositionedDirectional(
              end: 18, top: h / 2, child: RoundButton(Icons.arrow_forward_ios, 'التالي', () => _go(1))),
        ]),
      ),
    );
  }

  Widget _slide(BuildContext context, Title t, Details d, double h) {
    final p = AppScope.of(context).lastProgress(t);
    final resumable = p?.resumable ?? false;
    final movie = t.kind == TitleKind.movie;
    final wide = d.backdrop.isNotEmpty;
    return Stack(fit: StackFit.expand, children: [
      if (wide)
        Art(d.backdrop, seed: t.name, cacheWidth: 1600, align: const Alignment(0, -.6))
      else ...[
        ColoredBox(color: Color.lerp(cardColor(t.name), C.bg, .35)!),
        // Without a wide picture the poster stands whole instead of being stretched.
        Positioned(
          top: 84,
          left: 0,
          right: 0,
          height: h * .44,
          child: Center(
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Art(t.poster, label: t.name)),
            ),
          ),
        ),
      ],
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, .2, .42, .97],
              colors: [Color(0xB3101218), Color(0x00101218), Color(0x33101218), C.bg]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(90, 0, 90, 56),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (d.logo.isNotEmpty)
            SizedBox(
                height: 120,
                width: 420,
                child: Art(d.logo, fit: BoxFit.contain, cacheWidth: 500, align: Alignment.bottomCenter))
          else
            Text(t.name,
                textAlign: TextAlign.center,
                maxLines: wide ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: wide ? 46 : 34, height: 1.25, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TitleFacts(title: t, details: d),
          if (d.plot.isNotEmpty) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Text(d.plot,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.7)),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.center, children: [
            FilledButton.icon(
              onPressed: () => resumable
                  ? unawaited(resume(context, t, p!))
                  : movie
                      ? playMovie(context, t)
                      : openTitle(context, t),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(resumable
                  ? 'كمّل هنا'
                  : movie
                      ? 'شوف هسه'
                      : 'الحلقات'),
            ),
            FilledButton(style: quietButton, onPressed: () => openTitle(context, t), child: const Text('التفاصيل')),
          ]),
        ]),
      ),
    ]);
  }
}
