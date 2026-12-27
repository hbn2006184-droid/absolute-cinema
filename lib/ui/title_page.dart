import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'home_page.dart' show BackPicture, TitleName;
import 'logo.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'seen_menu.dart';
import 'trailer.dart';
import 'widgets.dart';

class TitlePage extends StatefulWidget {
  const TitlePage({super.key, required this.title});
  final Title title;
  @override
  State<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends State<TitlePage> {
  late Title _t = widget.title;
  int? _season;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: FutureBuilder<Details>(
        future: s.details(_t),
        builder: (context, snap) => Stack(children: [
          ListView(padding: const EdgeInsets.only(bottom: 40), children: Phone.of(context) ? _phone(context, s, snap.data) : _body(context, s, snap.data)),
          PositionedDirectional(
              top: Phone.of(context) ? topOf(context) + 6 : 22,
              start: Phone.of(context) ? 12 : 26,
              child: RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()))),
        ]),
      ),
    );
  }

  List<Widget> _body(BuildContext context, AppState s, Details? got) {
    final d = got ?? const Details();
    final versions = s.versions(_t);
    final similar = got == null ? const <Title>[] : s.similarTo(_t, d);
    final people = [...d.crew, ...d.cast.where((c) => !d.crew.any((m) => m.name == c.name))];
    final screen = MediaQuery.sizeOf(context);
    return [
      ConstrainedBox(
        constraints: BoxConstraints(minHeight: (screen.height * .74).clamp(520.0, 900.0)),
        child: Stack(children: [
          Positioned.fill(child: BackPicture(title: _t, details: d)),
          Padding(
            padding: EdgeInsets.fromLTRB(padOf(context), 120, padOf(context), 30),
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: 740, minHeight: (screen.height * .74).clamp(520.0, 900.0) - 150),
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TitleName(title: _t, details: d),
                      const SizedBox(height: 14),
                      TitleFacts(title: _t, details: d),
                      const SizedBox(height: 14),
                      if (got == null) const Loading(width: 48),
                      if (d.plot.isNotEmpty) Text(d.plot, style: const TextStyle(fontSize: 17, height: 1.85)),
                      if (s.letterboxd.about(_t, d) case final rated when rated.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Ratings(rated),
                      ],
                      const SizedBox(height: 24),
                      _buttons(context, s, d),
                      if (versions.length > 1) ...[
                        const SizedBox(height: 24),
                        const Text('النسخة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 10),
                        Wrap(spacing: 10, runSpacing: 10, children: [
                          for (final v in versions)
                            Choice(v.rawName,
                                tip: s.shelf(v.kind).categoryNames[v.categoryId],
                                on: v.id == _t.id,
                                onTap: () => setState(() {
                                      _t = v;
                                      _season = null;
                                    })),
                        ]),
                      ],
                    ]),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      if (d.episodes.isNotEmpty) ..._episodes(context, s, d),
      ..._rest(context, s, d, got, people, similar),
    ];
  }

  /// Cast and similar titles, the same on every screen.
  List<Widget> _rest(BuildContext context, AppState s, Details d, Details? got, List<Person> people, List<Title> similar) {
    final movie = _t.kind == TitleKind.movie;
    final w = posterWidth(context);
    return [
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
          title: movie ? 'أفلام تشبهه' : 'مسلسلات تشبهه',
          height: w * 1.5,
          itemWidth: w,
          count: similar.length,
          item: (c, i) => PosterCard(similar[i], onTap: () => openTitle(c, similar[i])),
        ),
      if (_t.available && s.tmdb != null && got != null)
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padOf(context) - 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => unawaited(showDialog<void>(context: context, builder: (_) => MatchDialog(title: _t))),
              child: Text(movie ? 'معلومات الفلم غلط؟' : 'معلومات المسلسل غلط؟'),
            ),
          ),
        ),
    ];
  }

  /// What the main button says and does.
  (String, VoidCallback?) _main(BuildContext context, AppState s, Details d) {
    final p = s.lastProgress(_t);
    final going = p != null && (p.resumable || p.upNext);
    final movie = _t.kind == TitleKind.movie;
    final watched = s.watchedOf(_t);

    void play() {
      if (going) {
        // The version on this page wins over the one it was started with.
        if (movie) return playMovie(context, _t);
        return unawaited(resume(context, _t, p));
      }
      if (movie) return playMovie(context, _t);
      final next = d.episodes.indexWhere((e) => !s.episodeSeen(_t, e));
      playEpisode(context, _t, d.episodes, next < 0 ? 0 : next);
    }

    final label = going
                ? 'كمّل، ${timeLeft(p)}'
                : movie
                    ? (watched.all ? 'شوفه مرة ثانية' : 'شوف هسه')
                    : watched.done == 0
                        ? 'ابدي من أول حلقة'
                        : watched.all
                            ? 'من البداية'
                            : 'الحلقة التالية';
    return (label, !movie && d.episodes.isEmpty ? null : play);
  }

  Widget _buttons(BuildContext context, AppState s, Details d) {
    final p = s.lastProgress(_t);
    final going = p != null && (p.resumable || p.upNext);
    final movie = _t.kind == TitleKind.movie;
    final watched = s.watchedOf(_t);
    final (label, play) = _main(context, s, d);
    return Wrap(spacing: 14, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (_t.available) ...[
        Btn(label, play, icon: Icons.play_arrow_rounded, height: 56),
        if (going && p.resumable && movie)
          Btn('من البداية', () => playMovie(context, _t, fromStart: true), tone: Tone.quiet, height: 56),
      ] else
        const Text('هذا العنوان مو موجود باشتراكك', style: TextStyle(color: C.muted, fontSize: 16)),
      if (d.trailer.isNotEmpty)
        Btn('التريلر', () => unawaited(showTrailer(context, d.trailer)),
            icon: Icons.smart_display_outlined, tone: Tone.quiet, height: 56),
      if (_t.available) ...[
        RoundButton(s.inMyList(_t) ? Icons.playlist_add_check_rounded : Icons.add_rounded,
            s.inMyList(_t) ? 'شيل من قائمتي' : 'أضف لقائمتي', () => s.toggleMyList(_t),
            color: C.raised, size: 56),
        RoundButton(Icons.check_rounded, watched.all ? 'ما شفته' : 'شفته',
            () => unawaited(s.setSeen(_t, !watched.all)),
            color: watched.all ? C.red : C.raised, size: 56),
        if (movie && s.letterboxd.me != null)
          if (d.tmdbId case final id?)
            RoundButton(Icons.star_outline_rounded, 'قيّمه بـ Letterboxd', () => rateFilm(id),
                color: C.raised, size: 56),
      ],
    ]);
  }

  bool _whole = false;

  List<Widget> _phone(BuildContext context, AppState s, Details? got) {
    final d = got ?? const Details();
    final movie = _t.kind == TitleKind.movie;
    final versions = s.versions(_t);
    final similar = got == null ? const <Title>[] : s.similarTo(_t, d);
    final people = [...d.crew, ...d.cast.where((c) => !d.crew.any((m) => m.name == c.name))];
    final p = s.lastProgress(_t);
    final watched = s.watchedOf(_t);
    final (label, play) = _main(context, s, d);
    final side = padOf(context);
    Widget small(IconData icon, String text, VoidCallback on, {bool lit = false}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: on,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                Icon(icon, size: 26, color: lit ? C.bright : C.text),
                const SizedBox(height: 5),
                Text(text, maxLines: 1, style: TextStyle(fontSize: 12, color: lit ? C.redText : C.muted)),
              ]),
            ),
          ),
        );
    return [
      SizedBox(
        height: (MediaQuery.sizeOf(context).height * .5).clamp(320.0, 480.0),
        child: Stack(fit: StackFit.expand, children: [
          BackPicture(title: _t, details: d),
          Positioned(left: 24, right: 24, bottom: 6, child: Center(child: TitleName(title: _t, details: d))),
        ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(side, 8, side, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: TitleFacts(title: _t, details: d)),
          const SizedBox(height: 16),
          if (_t.available) ...[
            Btn(label, play, icon: Icons.play_arrow_rounded, height: 52, wide: true),
            if (p != null && p.resumable && movie) ...[
              const SizedBox(height: 8),
              Btn('من البداية', () => playMovie(context, _t, fromStart: true), tone: Tone.quiet, height: 46, wide: true),
            ],
          ] else
            const Text('هذا العنوان مو موجود باشتراكك',
                textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 15)),
          const SizedBox(height: 8),
          Row(children: [
            if (_t.available) ...[
              small(s.inMyList(_t) ? Icons.playlist_add_check_rounded : Icons.add_rounded, 'قائمتي', () => s.toggleMyList(_t),
                  lit: s.inMyList(_t)),
              small(watched.all ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded, 'شفته',
                  () => unawaited(s.setSeen(_t, !watched.all)),
                  lit: watched.all),
            ],
            if (d.trailer.isNotEmpty)
              small(Icons.smart_display_outlined, 'التريلر', () => unawaited(showTrailer(context, d.trailer))),
            if (_t.available && movie && s.letterboxd.me != null)
              if (d.tmdbId case final id?) small(Icons.star_outline_rounded, 'قيّمه', () => rateFilm(id)),
          ]),
          const SizedBox(height: 8),
          if (got == null) const Center(child: Loading(width: 44)),
          if (d.plot.isNotEmpty)
            GestureDetector(
              onTap: () => setState(() => _whole = !_whole),
              child: Text(d.plot,
                  maxLines: _whole ? null : 4,
                  overflow: _whole ? null : TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.8)),
            ),
          if (s.letterboxd.about(_t, d) case final rated when rated.isNotEmpty) ...[
            const SizedBox(height: 16),
            Ratings(rated),
          ],
          if (versions.length > 1) ...[
            const SizedBox(height: 20),
            Text('النسخة', style: headingOf(context)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in versions)
                Choice(v.rawName, on: v.id == _t.id, onTap: () => setState(() {
                      _t = v;
                      _season = null;
                    })),
            ]),
          ],
          const SizedBox(height: 22),
        ]),
      ),
      if (d.episodes.isNotEmpty) ..._phoneEpisodes(context, s, d),
      ..._rest(context, s, d, got, people, similar),
    ];
  }

  /// Episodes run down the page on a phone, one under the other.
  List<Widget> _phoneEpisodes(BuildContext context, AppState s, Details d) {
    final seasons = d.seasons;
    final season = _season ?? _firstSeason(s, d);
    final list = d.episodes.where((e) => e.season == season).toList();
    final seen = list.where((e) => s.episodeSeen(_t, e)).length;
    final all = seen == list.length;
    final side = padOf(context);
    String name(int n) => n == 0 ? 'حلقات خاصة' : 'الموسم $n';
    return [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Row(children: [
          if (seasons.length > 1)
            DropPill<int>(
                name: '',
                value: season,
                options: {for (final n in seasons) n: name(n)},
                onPick: (n) => setState(() => _season = n))
          else
            Text('الحلقات', style: headingOf(context)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(seen == 0 ? '${list.length} حلقة' : 'شفت $seen من ${list.length}',
                  style: const TextStyle(color: C.muted, fontSize: 14))),
          IconButton(
              tooltip: all ? 'ما شفت هذا الموسم' : 'شفت الموسم كله',
              onPressed: () => s.setEpisodesSeen(_t, d.episodes, list, !all),
              icon: Icon(Icons.done_all_rounded, color: all ? C.bright : C.muted)),
        ]),
      ),
      const SizedBox(height: 6),
      for (final e in list) _EpisodeRow(title: _t, all: d.episodes, episode: e, poster: d.backdrop),
      const SizedBox(height: 22),
    ];
  }

  int _firstSeason(AppState s, Details d) {
    final last = s.lastProgress(_t);
    if (last != null && d.seasons.contains(last.season)) return last.season;
    return d.episodes.where((e) => !s.episodeSeen(_t, e)).firstOrNull?.season ?? d.seasons.first;
  }

  List<Widget> _episodes(BuildContext context, AppState s, Details d) {
    final seasons = d.seasons;
    final season = _season ?? _firstSeason(s, d);
    final list = d.episodes.where((e) => e.season == season).toList();
    final seen = list.where((e) => s.episodeSeen(_t, e)).length;
    final all = seen == list.length;
    // Opens at the episode to watch now.
    final at = list.indexWhere((e) => !s.episodeSeen(_t, e));
    return [
      if (seasons.length > 1)
        Padding(
          padding: EdgeInsets.fromLTRB(padOf(context), 0, padOf(context), 16),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            for (final n in seasons)
              Choice(n == 0 ? 'حلقات خاصة' : 'الموسم $n',
                  on: n == season, onTap: () => setState(() => _season = n)),
          ]),
        ),
      Shelf(
        key: ValueKey(season),
        title: seasons.length > 1 ? 'حلقات الموسم $season' : 'الحلقات',
        subtitle: seen == 0 ? '${list.length} حلقة' : 'شفت $seen من ${list.length}',
        startAt: at < 0 ? 0 : at,
        trailing: TextButton(
          onPressed: () => s.setEpisodesSeen(_t, d.episodes, list, !all),
          child: Text(all ? 'ما شفت هذا الموسم' : 'شفت الموسم كله'),
        ),
        height: 258,
        itemWidth: 300,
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
    final art = Art(e.image.isNotEmpty ? e.image : poster, cacheWidth: 500);
    final name = e.title.isEmpty ? 'الحلقة ${e.number}' : e.title;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 169,
        width: 300,
        child: Pop(
          label: 'الحلقة ${e.number}${seen ? '، شفتها' : ''}',
          radius: 12,
          scale: 1.06,
          glow: art,
          onTap: () => playEpisode(context, title, all, all.indexOf(e)),
          onMenu: (at) => unawaited(showEpisodeMenu(context, title, all, e, at)),
          over: IgnorePointer(
            child: Container(
              width: 54,
              height: 54,
              decoration: const BoxDecoration(color: C.red, shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, size: 30),
            ),
          ),
          child: Stack(fit: StackFit.expand, children: [
            art,
            if (seen) const ColoredBox(color: Color(0x800A0A0C)),
            PositionedDirectional(top: 9, end: 9, child: Tag(child: Text('${e.number}', style: const TextStyle(fontWeight: FontWeight.w700)))),
            if (seen) const PositionedDirectional(top: 9, start: 9, child: SeenMark()),
            if (p != null && p.resumable)
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                    value: p.fraction, minHeight: 5, backgroundColor: const Color(0x99000000)),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 11),
      Text(name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      if (e.plot.isNotEmpty) ...[
        const SizedBox(height: 3),
        Text(e.plot,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: C.muted, fontSize: 14, height: 1.5)),
      ],
    ]);
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({required this.title, required this.all, required this.episode, required this.poster});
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
    return InkWell(
      onTap: () => playEpisode(context, title, all, all.indexOf(e)),
      onLongPress: () {
        final box = context.findRenderObject()! as RenderBox;
        unawaited(showEpisodeMenu(context, title, all, e, box.localToGlobal(box.size.center(Offset.zero))));
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: padOf(context), vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 132,
              height: 75,
              child: Stack(fit: StackFit.expand, children: [
                Art(e.image.isNotEmpty ? e.image : poster, cacheWidth: 400),
                if (seen) const ColoredBox(color: Color(0x800A0A0C)),
                if (seen)
                  const PositionedDirectional(top: 5, start: 5, child: SeenMark(size: 20))
                else
                  const Center(child: Icon(Icons.play_circle_fill_rounded, size: 32, color: Color(0xE6FFFFFF))),
                if (p != null && p.resumable)
                  Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                          value: p.fraction, minHeight: 4, backgroundColor: const Color(0x99000000))),
              ]),
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e.number}. ${e.title.isEmpty ? 'الحلقة ${e.number}' : e.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              if (e.plot.isNotEmpty)
                Text(e.plot,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.6, color: C.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Lets the viewer say which title this really is, when the source's name led to the wrong one.
class MatchDialog extends StatefulWidget {
  const MatchDialog({super.key, required this.title});
  final Title title;
  @override
  State<MatchDialog> createState() => _MatchDialogState();
}

class _MatchDialogState extends State<MatchDialog> {
  late final _text = TextEditingController(text: widget.title.name);
  Future<List<Title>>? _found;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _search() => _found = AppScope.read(context).tmdb?.searchTitles(widget.title.kind, _text.text.trim());

  @override
  Widget build(BuildContext context) => Dialog(
        child: SizedBox(
          width: 640,
          height: 680,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(26, 20, 14, 12),
              child: Row(children: [
                const Expanded(
                    child: Text('أي واحد هذا؟', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
                IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: TextField(
                controller: _text,
                onSubmitted: (_) => setState(_search),
                decoration: InputDecoration(
                    hintText: 'الاسم الصحيح',
                    suffixIcon: IconButton(
                        tooltip: 'ابحث', onPressed: () => setState(_search), icon: const Icon(Icons.search))),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Title>>(
                future: _found,
                builder: (context, snap) {
                  final list = snap.data;
                  if (snap.connectionState != ConnectionState.done) return const Center(child: Loading());
                  if (list == null || list.isEmpty) {
                    return const Center(child: Text('ما لقينا شي بهذا الاسم', style: TextStyle(color: C.muted)));
                  }
                  return ListView(padding: const EdgeInsets.all(14), children: [
                    for (final t in list)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        leading: SizedBox(
                            width: 44,
                            height: 66,
                            child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Art(t.poster))),
                        title: Text(t.name),
                        subtitle: Text([t.rawName, if (t.year != null) '${t.year}'].where((x) => x != t.name).join('، ')),
                        onTap: () {
                          AppScope.read(context).setMatch(widget.title, t.tmdbId!);
                          Navigator.pop(context);
                        },
                      ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      );
}
