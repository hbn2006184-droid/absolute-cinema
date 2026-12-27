import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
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
        builder: (context, snap) {
          final d = snap.data ?? const Details();
          final poster = d.poster.isNotEmpty ? d.poster : _t.poster;
          final back = RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()));
          return LayoutBuilder(builder: (context, box) {
            final body = _body(context, s, d, !snap.hasData);
            if (box.maxWidth < 900) {
              return Stack(children: [
                ListView(children: [
                  SizedBox(
                      height: 380,
                      child: Art(d.backdrop.isNotEmpty ? d.backdrop : poster, label: _t.name, cacheWidth: 1000)),
                  const SizedBox(height: 24),
                  ...body,
                ]),
                PositionedDirectional(top: 16, start: 16, child: back),
              ]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: (box.maxWidth * .31).clamp(300.0, 620.0),
                child: Stack(fit: StackFit.expand, children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 0, 14),
                    child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Art(poster, label: _t.name, cacheWidth: 900)),
                  ),
                  PositionedDirectional(top: 28, start: 28, child: back),
                ]),
              ),
              Expanded(child: ListView(padding: const EdgeInsets.symmetric(vertical: 48), children: body)),
            ]);
          });
        },
      ),
    );
  }

  Widget _pad(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: pagePad), child: child);

  List<Widget> _body(BuildContext context, AppState s, Details d, bool loading) {
    final versions = s.versions(_t);
    final p = s.lastProgress(_t);
    final resumable = p?.resumable ?? false;
    final movie = _t.kind == TitleKind.movie;
    final similar = loading ? const <Title>[] : s.similarTo(_t, d);
    void play() {
      if (resumable) {
        unawaited(resume(context, _t, p!));
      } else if (movie) {
        playMovie(context, _t);
      } else {
        // After a finished episode, start the one that follows it.
        final last = p == null ? -1 : d.episodes.indexWhere((e) => e.id == p.itemId);
        playEpisode(context, _t, d.episodes, last + 1 < d.episodes.length ? last + 1 : 0);
      }
    }

    return [
      _pad(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (d.logo.isNotEmpty)
          SizedBox(
              height: 130,
              width: 440,
              child: Art(d.logo, fit: BoxFit.contain, align: Alignment.centerRight, cacheWidth: 500))
        else
          Text(_t.name, style: const TextStyle(fontSize: 42, height: 1.3, fontWeight: FontWeight.w700)),
        const SizedBox(height: 14),
        TitleFacts(title: _t, details: d),
        const SizedBox(height: 14),
        if (loading) const SizedBox(width: 220, child: LinearProgressIndicator(minHeight: 2)),
        if (d.plot.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Text(d.plot, style: const TextStyle(fontSize: 16, height: 1.85)),
          ),
        if (d.director.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('${movie ? 'إخراج' : 'من عمل'}: ${d.director}', style: const TextStyle(color: C.muted)),
        ],
        const SizedBox(height: 22),
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (_t.available) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(220, 56)),
              onPressed: !movie && d.episodes.isEmpty ? null : play,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(resumable
                  ? 'كمّل، ${timeLeft(p!)}'
                  : movie
                      ? 'شوف هسه'
                      : p == null
                          ? 'ابدي من أول حلقة'
                          : 'الحلقة التالية'),
            ),
            if (resumable && movie)
              FilledButton(
                  style: quietButton,
                  onPressed: () => playMovie(context, _t, fromStart: true),
                  child: const Text('من البداية')),
            FilledButton.icon(
              style: quietButton,
              onPressed: () => s.toggleMyList(_t),
              icon: Icon(s.inMyList(_t) ? Icons.check : Icons.add),
              label: Text(s.inMyList(_t) ? 'بقائمتي' : 'أضف لقائمتي'),
            ),
          ] else
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('هذا العنوان مو موجود باشتراكك', style: TextStyle(color: C.muted))),
          if (d.trailer.isNotEmpty)
            FilledButton.icon(
              style: quietButton,
              onPressed: () => unawaited(launchUrl(Uri.https('www.youtube.com', '/watch', {'v': d.trailer}))),
              icon: const Icon(Icons.smart_display_outlined),
              label: const Text('الإعلان'),
            ),
        ]),
        if (versions.length > 1) ...[
          const SizedBox(height: 26),
          const Text('النسخة', style: heading),
          const SizedBox(height: 12),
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
        const SizedBox(height: 34),
      ])),
      if (d.episodes.isNotEmpty) ..._episodes(context, s, d, p),
      if (d.cast.isNotEmpty)
        Shelf(
          title: 'الممثلين',
          height: 164,
          itemWidth: 112,
          count: d.cast.length,
          item: (_, i) => _person(d.cast[i]),
        ),
      if (similar.isNotEmpty)
        Shelf(
          title: movie ? 'أفلام تشبهه' : 'مسلسلات تشبهه',
          height: 234,
          itemWidth: 156,
          count: similar.length,
          item: (c, i) => PosterCard(similar[i], onTap: () => openTitle(c, similar[i])),
        ),
    ];
  }

  Widget _person(Person p) => Column(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            width: 84,
            height: 84,
            child: p.photo.isEmpty
                ? ColoredBox(color: cardColor(p.name), child: const Icon(Icons.person, size: 38))
                : Art(p.photo, seed: p.name, cacheWidth: 180, align: const Alignment(0, -.6)),
          ),
        ),
        const SizedBox(height: 8),
        Text(p.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        if (p.role.isNotEmpty)
          Text(p.role,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
      ]);

  List<Widget> _episodes(BuildContext context, AppState s, Details d, Progress? last) {
    final seasons = d.seasons;
    final season = _season ?? (last != null && seasons.contains(last.season) ? last.season : seasons.first);
    final list = d.episodes.where((e) => e.season == season).toList();
    return [
      if (seasons.length > 1)
        _pad(Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final n in seasons) Choice('الموسم $n', on: n == season, onTap: () => setState(() => _season = n)),
          ]),
        )),
      Shelf(
        key: ValueKey(season),
        title: seasons.length > 1 ? 'حلقات الموسم $season' : 'الحلقات',
        height: 206,
        itemWidth: 250,
        count: list.length,
        item: (c, i) {
          final e = list[i];
          final p = s.progressOf(TitleKind.series, e.id);
          final name = e.title.isEmpty ? 'الحلقة ${e.number}' : e.title;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: 141,
              width: 250,
              child: Tappable(
                label: 'الحلقة ${e.number}',
                onTap: () => playEpisode(c, _t, d.episodes, d.episodes.indexOf(e)),
                child: Stack(fit: StackFit.expand, children: [
                  Art(e.image, label: 'الحلقة ${e.number}', seed: '${_t.name}$season', cacheWidth: 500),
                  if (p != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                          value: p.done ? 1 : p.fraction, minHeight: 5, backgroundColor: const Color(0x66FFFFFF)),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 9),
            Text('${e.number}. $name',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (e.plot.isNotEmpty)
              Text(e.plot,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 13)),
          ]);
        },
      ),
    ];
  }
}
