import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/grouping.dart' show qualityOf;
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/bells.dart';
import 'home_page.dart' show BackPicture, TitleName;
import 'logo.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'phone_tabs.dart';
import 'seen_menu.dart';
import 'title_page.dart' show BellButton, MatchDialog;
import 'trailer.dart';
import 'tips.dart';
import 'widgets.dart';

/// A movie or a series as a phone shows it.
class PhoneTitle extends StatefulWidget {
  const PhoneTitle({super.key, required this.title});
  final Title title;
  @override
  State<PhoneTitle> createState() => _PhoneTitleState();
}

class _PhoneTitleState extends State<PhoneTitle> {
  late Title _t = widget.title;
  final _scroll = ScrollController();
  int? _season;
  bool _whole = false;

  bool get _movie => _t.kind == TitleKind.movie;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final tall = (MediaQuery.sizeOf(context).height * .6).clamp(400.0, 600.0);
    return Scaffold(
      body: PhoneFrame(
        child: FutureBuilder<Details>(
          future: s.details(_t),
          builder: (context, snap) => Stack(children: [
            ListView(
                controller: _scroll,
                padding: EdgeInsets.only(bottom: 30 + tabsOf(context)),
                children: _body(context, s, snap.data, tall)),
            _bar(context, s, snap.data ?? const Details(), tall),
          ]),
        ),
      ),
    );
  }

  /// Back, the name once the picture has gone, and the rest in a menu.
  Widget _bar(BuildContext context, AppState s, Details d, double tall) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: AnimatedBuilder(
          animation: _scroll,
          builder: (context, buttons) {
            final at = _scroll.hasClients ? _scroll.offset : 0.0;
            final shown = ((at - tall * .55) / 70).clamp(0.0, 1.0);
            return ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16 * shown, sigmaY: 16 * shown),
                child: Container(
                  color: C.bg.withValues(alpha: .72 * shown),
                  padding: EdgeInsets.fromLTRB(14, topOf(context) + 6, 14, 8),
                  child: Row(children: [
                    RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Opacity(
                        opacity: shown,
                        child: Text(_t.name,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (!_movie && _t.available && Bells.here) ...[BellButton(_t), const SizedBox(width: 10)],
                    buttons!,
                  ]),
                ),
              ),
            );
          },
          child: _menu(context, s, d),
        ),
      );

  Widget _menu(BuildContext context, AppState s, Details d) {
    final p = s.lastProgress(_t);
    final items = <(String, IconData, VoidCallback)>[
      ('رشّحه لصديق', Icons.send_rounded, () => showTip(context, _t, poster: d.poster, tmdbId: d.tmdbId)),
      if (_movie && p != null && p.resumable)
        ('شغّله من البداية', Icons.replay_rounded, () => playMovie(context, _t, fromStart: true)),
      if (_movie && s.letterboxd.me != null)
        if (d.tmdbId case final id?) ('قيّمه بـ Letterboxd', Icons.star_outline_rounded, () => rateFilm(id)),
      if (!_movie && _t.available)
        (
          s.watchedOf(_t).all ? 'ما شفت المسلسل' : 'شفت المسلسل كله',
          Icons.done_all_rounded,
          () => unawaited(s.setSeen(_t, !s.watchedOf(_t).all))
        ),
      if (_t.available && s.tmdb != null)
        (
          'المعلومات غلط؟',
          Icons.help_outline_rounded,
          () => unawaited(showDialog<void>(context: context, builder: (_) => MatchDialog(title: _t)))
        ),
    ];
    if (items.isEmpty) return const SizedBox(width: 42);
    return PopupMenuButton<int>(
      tooltip: 'خيارات',
      onSelected: (i) => items[i].$3(),
      itemBuilder: (_) => [
        for (final (i, x) in items.indexed)
          PopupMenuItem(
              value: i,
              child: Row(children: [Icon(x.$2, size: 21, color: C.muted), const SizedBox(width: 12), Text(x.$1)])),
      ],
      child: Container(
          width: 42,
          height: 42,
          decoration: const BoxDecoration(color: C.glass, shape: BoxShape.circle),
          child: const Icon(Icons.more_horiz_rounded, size: 21)),
    );
  }

  (String, VoidCallback?) _main(BuildContext context, AppState s, Details d) {
    final p = s.lastProgress(_t);
    final watched = s.watchedOf(_t);
    if (p != null && (p.resumable || p.upNext)) {
      // The version on this page wins over the one it was started with.
      return (_movie ? 'كمّل، ${timeLeft(p)}' : 'كمّل م${p.season} ح${p.episode}', _movie ? () => playMovie(context, _t) : () => unawaited(resume(context, _t, p)));
    }
    if (_movie) return (watched.all ? 'شوفه مرة ثانية' : 'شوف هسه', () => playMovie(context, _t));
    final next = d.episodes.indexWhere((e) => !s.episodeSeen(_t, e));
    return (
      watched.all ? 'من البداية' : (watched.done > 0 ? 'الحلقة التالية' : 'شوف هسه'),
      d.episodes.isEmpty ? null : () => playEpisode(context, _t, d.episodes, next < 0 ? 0 : next)
    );
  }

  Widget _chip(String name, String value, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(color: const Color(0x99232327), borderRadius: BorderRadius.circular(16)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
          const SizedBox(width: 6),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ]),
      );

  List<Widget> _body(BuildContext context, AppState s, Details? got, double tall) {
    final d = got ?? const Details();
    final side = padOf(context);
    final versions = s.versions(_t);
    final watched = s.watchedOf(_t);
    final (label, play) = _main(context, s, d);
    final year = d.year ?? _t.year;
    final rated = s.letterboxd.about(_t, d);
    final quality = qualityOf(_t.rawName);
    final facts = [
      if (d.genres.isNotEmpty) d.genres.take(2).join('، ') else if (_t.genre.isNotEmpty) _t.genre,
      if (year != null) '$year',
      if (d.seasons.isNotEmpty) d.seasons.length == 1 ? 'موسم واحد' : '${d.seasons.length} مواسم',
      if (_movie && d.minutes >= 60) '${d.minutes ~/ 60} س ${d.minutes % 60} د' else if (_movie && d.minutes > 0) '${d.minutes} د',
      if (d.age.isNotEmpty) d.age,
    ];
    final similar = got == null ? const <Title>[] : s.similarTo(_t, d);
    final people = [...d.crew, ...d.cast.where((c) => !d.crew.any((m) => m.name == c.name))];
    final clips = d.clips.isNotEmpty
        ? d.clips
        : [if (d.trailer.isNotEmpty) ClipInfo(d.trailer, 'التريلر', 'تريلر')];
    final w = posterWidth(context);
    final info = [
      if (d.director.isNotEmpty) (_movie ? 'المخرج' : 'صانع المسلسل', d.director),
      if (d.released.isNotEmpty) (_movie ? 'تاريخ العرض' : 'أول عرض', d.released),
      if (d.language.isNotEmpty) ('اللغة الأصلية', d.language),
      if (d.status.isNotEmpty) ('الحالة', d.status),
      if (d.originalName.isNotEmpty && d.originalName != _t.name) ('الاسم الأصلي', d.originalName),
      if (d.genres.length > 2) ('النوع', d.genres.join('، ')),
    ];
    return [
      SizedBox(
        height: tall,
        child: Stack(fit: StackFit.expand, children: [
          BackPicture(title: _t, details: d),
          Positioned(
            left: side,
            right: side,
            bottom: 4,
            child: Column(children: [
              TitleName(title: _t, details: d),
              const SizedBox(height: 8),
              Text(facts.join('  •  '),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Color(0xFFBDB9B5))),
              const SizedBox(height: 10),
              Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
                Rated(_t, before: d.rating, (_, rating, imdb) => imdb
                    ? _chip('IMDb', rating.toStringAsFixed(1), const Color(0xFFF2C230))
                    : _chip('TMDB', '${(rating * 10).round()}%', const Color(0xFF5BC0E8))),
                for (final (m, f) in rated.take(3))
                  if (f.rating case final v?)
                    _chip(m.me ? 'تقييمك' : m.shown, '${v == v.roundToDouble() ? v.toInt() : v}/5', const Color(0xFFF2C230)),
              ]),
              const SizedBox(height: 18),
              if (_t.available)
                Row(children: [
                  _round(s.inMyList(_t) ? Icons.check_rounded : Icons.add_rounded,
                      s.inMyList(_t) ? 'شيل من قائمتي' : 'أضف لقائمتي', () => s.toggleMyList(_t),
                      on: s.inMyList(_t)),
                  const SizedBox(width: 12),
                  Expanded(child: Btn(label, play, icon: Icons.play_arrow_rounded, height: 52, wide: true)),
                  const SizedBox(width: 12),
                  _round(watched.all ? Icons.visibility_rounded : Icons.visibility_outlined, watched.all ? 'ما شفته' : 'شفته',
                      () => unawaited(s.setSeen(_t, !watched.all)),
                      on: watched.all),
                ])
              else
                const Text('هذا العنوان مو موجود باشتراكك', style: TextStyle(color: C.muted)),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(side, 10, side, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_t.available && quality != Quality.normal && versions.length < 2)
            Center(child: Text(quality.label, style: const TextStyle(color: C.muted, fontSize: 13))),
          if (versions.length > 1)
            Center(
              child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                for (final v in versions)
                  Choice(_versionName(s, v), on: v.id == _t.id, onTap: () => setState(() {
                        s.keepCopy(v);
                        _t = v;
                        _season = null;
                      })),
              ]),
            ),
          if (got == null) const Padding(padding: EdgeInsets.all(16), child: Center(child: Loading(width: 44))),
          if (d.plot.isNotEmpty) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => setState(() => _whole = !_whole),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.plot,
                    maxLines: _whole ? null : 3,
                    overflow: _whole ? null : TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, height: 1.75, color: Color(0xFFBDB9B5))),
                if (d.plot.length > 140)
                  Text(_whole ? 'أقصر' : 'المزيد', style: const TextStyle(color: C.redText, fontWeight: FontWeight.w600)),
              ]),
            ),
          ],
        ]),
      ),
      if (d.episodes.isNotEmpty) ..._episodes(context, s, d),
      if (clips.isNotEmpty)
        Shelf(
          title: 'التريلر والمقاطع',
          height: 156,
          itemWidth: 256,
          count: clips.length,
          item: (c, i) => _ClipCard(clips[i]),
        ),
      if (people.isNotEmpty)
        Shelf(
          title: 'طاقم العمل',
          height: peopleSize(context).height,
          itemWidth: peopleSize(context).width,
          count: people.length,
          item: (_, i) => PersonCard(people[i]),
        ),
      if (similar.isNotEmpty)
        Shelf(
          title: _movie ? 'أفلام تشبهه' : 'مسلسلات تشبهه',
          height: w * 1.5 + 28,
          itemWidth: w,
          count: similar.length,
          item: (c, i) => Column(children: [
            PosterCard(similar[i], onTap: () => openTitle(c, similar[i])),
            const Spacer(),
            Text(similar[i].name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.3)),
          ]),
        ),
      if (info.isNotEmpty) ...[
        Padding(
            padding: EdgeInsets.fromLTRB(side, 4, side, 14), child: Text('معلومات', style: headingOf(context))),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: LayoutBuilder(
            builder: (_, box) => Wrap(runSpacing: 16, spacing: 16, children: [
              for (final (name, value) in info)
                SizedBox(
                  width: (box.maxWidth - 16) / 2,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(fontSize: 13, color: C.muted)),
                    const SizedBox(height: 2),
                    Text(value, style: const TextStyle(fontSize: 15)),
                  ]),
                ),
            ]),
          ),
        ),
      ],
    ];
  }

  /// What sets a version apart from the others: its quality and whether it is dubbed.
  String _versionName(AppState s, Title v) {
    final about = '${v.rawName} ${s.shelf(v.kind).categoryNames[v.categoryId] ?? ''}';
    final parts = [
      qualityOf(v.rawName).label,
      if (about.contains('مدبلج')) 'مدبلج' else if (about.contains('مترجم')) 'مترجم',
    ];
    final name = parts.join(' ');
    final same = s.versions(_t).where((x) => qualityOf(x.rawName) == qualityOf(v.rawName)).length;
    return same > 1 && parts.length < 2 ? v.rawName : name;
  }

  Widget _round(IconData icon, String tip, VoidCallback tap, {bool on = false}) =>
      RoundButton(icon, tip, tap, size: 52, color: const Color(0xCC232327), iconColor: on ? const Color(0xFFFF5A63) : Colors.white);

  List<Widget> _episodes(BuildContext context, AppState s, Details d) {
    final seasons = d.seasons;
    final last = s.lastProgress(_t);
    final season = _season ??
        (last != null && seasons.contains(last.season)
            ? last.season
            : d.episodes.where((e) => !s.episodeSeen(_t, e)).firstOrNull?.season ?? seasons.first);
    final list = d.episodes.where((e) => e.season == season).toList();
    final seen = list.where((e) => s.episodeSeen(_t, e)).length;
    final all = seen == list.length;
    final at = list.indexWhere((e) => !s.episodeSeen(_t, e));
    String name(int n) => n == 0 ? 'حلقات خاصة' : 'الموسم $n';
    return [
      if (seasons.length > 1)
        Padding(
          padding: EdgeInsets.fromLTRB(padOf(context), 0, padOf(context), 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: DropPill<int>(
                name: '',
                value: season,
                options: {for (final n in seasons) n: name(n)},
                onPick: (n) => setState(() => _season = n)),
          ),
        ),
      Shelf(
        key: ValueKey(season),
        title: seasons.length > 1 ? 'الحلقات' : name(season),
        subtitle: seen == 0 ? '${list.length} حلقة' : 'شفت $seen من ${list.length}',
        startAt: at < 0 ? 0 : at,
        trailing: IconButton(
            tooltip: all ? 'ما شفت هذا الموسم' : 'شفت الموسم كله',
            onPressed: () => s.setEpisodesSeen(_t, d.episodes, list, !all),
            icon: Icon(Icons.done_all_rounded, color: all ? const Color(0xFFFF5A63) : C.muted)),
        height: 208,
        itemWidth: 282,
        count: list.length,
        item: (c, i) => _EpisodeCard(title: _t, all: d.episodes, episode: list[i], poster: d.backdrop),
      ),
    ];
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard({required this.title, required this.all, required this.episode, required this.poster});
  final Title title;
  final List<Episode> all;
  final Episode episode;
  final String poster;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = episode;
    final seen = s.episodeSeen(title, e);
    final p = s.progressOf(TitleKind.series, e.id);
    return Pop(
      label: 'الحلقة ${e.number}${seen ? '، شفتها' : ''}',
      radius: 16,
      onTap: () => playEpisode(context, title, all, all.indexOf(e)),
      onMenu: (at) => unawaited(showEpisodeMenu(context, title, all, e, at)),
      child: Stack(fit: StackFit.expand, children: [
        Art(e.image.isNotEmpty ? e.image : poster, cacheWidth: 850),
        if (seen) const ColoredBox(color: Color(0x660A0A0C)),
        const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  stops: [0, .42, .8],
                  colors: [Color(0xF20A0A0C), Color(0xB30A0A0C), C.clear])),
        ),
        if (seen) const PositionedDirectional(top: 10, start: 10, child: SeenMark(size: 24)),
        PositionedDirectional(
          start: 14,
          end: 14,
          bottom: 13,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tag(small: true, child: Text('م${e.season} ح${e.number}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
            const SizedBox(height: 6),
            Text(e.title.isEmpty ? 'الحلقة ${e.number}' : e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            if (e.plot.isNotEmpty)
              Text(e.plot,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.6, color: Color(0xFFBDB9B5))),
            if (e.seconds > 59)
              Row(children: [
                const Icon(Icons.play_arrow_rounded, size: 16, color: C.muted),
                const SizedBox(width: 3),
                Text('${e.seconds ~/ 60} د', style: const TextStyle(fontSize: 12, height: 1.6, color: C.muted)),
              ]),
          ]),
        ),
        if (p != null && p.resumable)
          Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(value: p.fraction, minHeight: 4, backgroundColor: const Color(0x99000000))),
      ]),
    );
  }
}

class _ClipCard extends StatelessWidget {
  const _ClipCard(this.clip);
  final ClipInfo clip;
  @override
  Widget build(BuildContext context) => Pop(
        label: clip.name,
        radius: 14,
        onTap: () => unawaited(showTrailer(context, clip.id)),
        child: Stack(fit: StackFit.expand, children: [
          Art(clip.picture, cacheWidth: 480),
          const DecoratedBox(
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: [0, .7],
                    colors: [Color(0xE60A0A0C), C.clear])),
          ),
          const Center(child: Icon(Icons.play_circle_fill_rounded, size: 44, color: Color(0xE6FFFFFF))),
          PositionedDirectional(
            start: 12,
            end: 12,
            bottom: 10,
            child: Row(children: [
              Tag.text(clip.type),
              const SizedBox(width: 9),
              Expanded(
                  child: Text(clip.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
            ]),
          ),
        ]),
      );
}
