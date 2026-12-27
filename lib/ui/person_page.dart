import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'logo.dart';
import 'open.dart';
import 'widgets.dart';

enum _Order { known, newest }

enum _Job { any, acted, directed }

/// An actor or a director, with everything they worked on. What the source has comes first.
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.person});
  final Person person;
  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  Future<PersonInfo?>? _info;
  TitleKind? _kind;
  _Job _job = _Job.any;
  _Order _order = _Order.known;
  bool _whole = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _info ??= _load();
  }

  Future<PersonInfo?> _load() async {
    final s = AppScope.read(context);
    final id = await s.personId(widget.person);
    return id == null ? null : s.person(id);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: FutureBuilder<PersonInfo?>(
        future: _info,
        builder: (context, snap) => Stack(children: [
          if (snap.connectionState != ConnectionState.done && !snap.hasData)
            const Center(child: Loading())
          else if (snap.data case final p?)
            _page(context, s, p)
          else
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.person.name, style: heading),
                const SizedBox(height: 10),
                Text(s.tmdb == null ? 'اربط TMDB من الإعدادات حتى تطلع أعماله' : 'ما لقينا معلومات عنه',
                    style: const TextStyle(color: C.muted)),
              ]),
            ),
          PositionedDirectional(
              top: 22,
              start: 26,
              child: RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()),
                  color: C.raised)),
        ]),
      ),
    );
  }

  Widget _page(BuildContext context, AppState s, PersonInfo p) {
    final works = p.works
        .where((w) => _kind == null || w.title.kind == _kind)
        .where((w) => switch (_job) { _Job.any => true, _Job.acted => w.acted, _Job.directed => w.directed })
        .toList();
    if (_order == _Order.newest) works.sort((a, b) => (b.title.year ?? 0).compareTo(a.title.year ?? 0));
    final mine = <String, Title>{}, rest = <Title>[];
    for (final w in works) {
      final t = s.inSource(w.title);
      if (t.available) {
        mine[t.key] ??= t;
      } else if (w.title.poster.isNotEmpty) {
        rest.add(t);
      }
    }
    final both = p.works.any((w) => w.acted) && p.works.any((w) => w.directed);
    final w = posterWidth(context);
    final grid = SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: w + 24, childAspectRatio: 2 / 3, crossAxisSpacing: 18, mainAxisSpacing: 20);
    SliverToBoxAdapter head(String text) => SliverToBoxAdapter(
        child: Padding(padding: const EdgeInsets.fromLTRB(pagePad, 18, pagePad, 20), child: Text(text, style: heading)));
    SliverPadding cards(List<Title> list, {bool dim = false}) => SliverPadding(
          padding: const EdgeInsets.fromLTRB(pagePad, 0, pagePad, 26),
          sliver: SliverGrid.builder(
              gridDelegate: grid,
              itemCount: list.length,
              itemBuilder: (c, i) => PosterCard(list[i], dim: dim, onTap: () => openTitle(c, list[i]))),
        );
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(child: _about(context, s, p)),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(pagePad, 0, pagePad, 6),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            Choice('الكل', on: _kind == null, onTap: () => setState(() => _kind = null)),
            Choice('أفلام', on: _kind == TitleKind.movie, onTap: () => setState(() => _kind = TitleKind.movie)),
            Choice('مسلسلات', on: _kind == TitleKind.series, onTap: () => setState(() => _kind = TitleKind.series)),
            const SizedBox(width: 10),
            if (both)
              DropPill<_Job>(
                  name: 'الدور',
                  value: _job,
                  lit: _job != _Job.any,
                  options: const {_Job.any: 'الكل', _Job.acted: 'كممثل', _Job.directed: 'كمخرج'},
                  onPick: (v) => setState(() => _job = v)),
            DropPill<_Order>(
                name: 'الترتيب',
                value: _order,
                options: const {_Order.known: 'الأشهر', _Order.newest: 'الأحدث'},
                onPick: (v) => setState(() => _order = v)),
          ]),
        ),
      ),
      if (mine.isNotEmpty) ...[head('موجود عندك (${mine.length})'), cards(mine.values.toList())],
      if (rest.isNotEmpty) ...[
        head(mine.isEmpty ? 'أعماله، ما موجود منها شي باشتراكك' : 'باقي أعماله'),
        cards(rest, dim: true),
      ],
      if (mine.isEmpty && rest.isEmpty)
        const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.all(60),
                child: Center(child: Text('ماكو أعمال بهذا الاختيار', style: TextStyle(color: C.muted))))),
    ]);
  }

  Widget _about(BuildContext context, AppState s, PersonInfo p) {
    final age = p.age(DateTime.now());
    final facts = [
      if (age != null) p.died == null ? 'عمره $age سنة' : 'توفى بعمر $age سنة',
      if (p.place.isNotEmpty) p.place,
    ];
    final followed = s.isFollowed(p.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(pagePad, 96, pagePad, 34),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
              width: 220,
              height: 300,
              child: p.photo.isEmpty
                  ? const ColoredBox(
                      color: C.raised, child: Center(child: Icon(Icons.person_rounded, size: 90, color: C.muted)))
                  : Art(p.photo, cacheWidth: 500)),
        ),
        const SizedBox(width: 36),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, style: const TextStyle(fontSize: 42, height: 1.3, fontWeight: FontWeight.w700)),
            if (facts.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(facts.join('، '), style: const TextStyle(color: C.muted, fontSize: 16)),
            ],
            const SizedBox(height: 18),
            Btn(followed ? 'تتابعه' : 'متابعة',
                () => s.toggleFollow(Person(p.name, id: p.id, photo: p.photo)),
                icon: followed ? Icons.check_rounded : Icons.add_rounded, tone: followed ? Tone.quiet : Tone.red),
            if (p.about.isNotEmpty) ...[
              const SizedBox(height: 20),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: Text(p.about,
                    maxLines: _whole ? null : 5,
                    overflow: _whole ? null : TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, height: 1.8)),
              ),
              if (p.about.length > 380)
                TextButton(
                    onPressed: () => setState(() => _whole = !_whole), child: Text(_whole ? 'أقصر' : 'اقرا الباقي')),
            ],
          ]),
        ),
      ]),
    );
  }
}
