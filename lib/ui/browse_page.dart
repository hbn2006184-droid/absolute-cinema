import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/genres.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import 'home_page.dart';
import 'open.dart';
import 'phone.dart';
import 'side_list.dart';
import 'widgets.dart';

enum _Sort {
  added('المضاف حديثاً'),
  rating('الأعلى تقييماً'),
  year('الأحدث إنتاجاً'),
  name('حسب الاسم');

  const _Sort(this.label);
  final String label;
}

/// Movies or series: rows for everything, a grid for one category or once a filter is on.
class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, required this.kind});
  final TitleKind kind;
  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  String _cat = allCategory;
  _Sort _sort = _Sort.added;
  Genre? _genre;
  (int, int)? _years;
  int _rating = 0;
  bool _unseen = false;
  Object? _madeFor;
  List<Title> _made = const [];

  static final _yearChoices = <(int, int)?, String>{
    null: 'الكل',
    for (final y in [DateTime.now().year, DateTime.now().year - 1]) (y, y): '$y',
    (2020, 2029): 'العشرينات',
    (2010, 2019): '2010 إلى 2019',
    (2000, 2009): '2000 إلى 2009',
    (1900, 1999): 'قبل 2000',
  };

  bool get _filtered => _genre != null || _years != null || _rating > 0 || _unseen;

  List<Title> _list(AppState app, Shelfful s) {
    final key = (s.titles as Object, _cat, _sort, _genre, _years, _rating, _unseen ? app.personalStamp : -1);
    if (_madeFor == key) return _made;
    _madeFor = key;
    // What the posters show, as far as it is known.
    final scores = <Title, double>{};
    double score(Title t) => scores[t] ??= app.imdb.known(t)?.rating ?? t.rating;
    bool fits(Title t) =>
        (_years == null || (t.year != null && t.year! >= _years!.$1 && t.year! <= _years!.$2)) &&
        (_rating == 0 || score(t) >= _rating) &&
        (_genre?.matches(app.about(t)) ?? true) &&
        (!_unseen || !app.watchedOf(t).all);
    return _made = (_cat == allCategory ? s.titles : s.inCategory[_cat] ?? const <Title>[]).where(fits).toList()
      ..sort((a, b) => switch (_sort) {
            _Sort.added => b.added.compareTo(a.added),
            _Sort.rating => score(b).compareTo(score(a)),
            _Sort.year => (b.year ?? 0).compareTo(a.year ?? 0),
            _Sort.name => a.name.compareTo(b.name),
          });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.shelf(widget.kind);
    if (s.titles.isEmpty) return LibraryStatus(state: app);
    final movie = widget.kind == TitleKind.movie;
    final grid = _cat != allCategory || _filtered || _sort != _Sort.added;
    if (Phone.of(context)) return _phone(app, s, grid || _all);
    return SideLayout(
      title: movie ? 'أفلام' : 'مسلسلات',
      selected: _cat,
      items: [Category(allCategory, movie ? 'كل الأفلام' : 'كل المسلسلات'), ...s.categories],
      onSelect: (id) => setState(() => _cat = id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _filters(),
        Expanded(child: grid ? _grid(app, s) : _rows(app, s)),
      ]),
    );
  }

  /// On a phone: everything in one grid with its filters, chosen from the menu.
  bool _all = false;

  void _home() => setState(() {
        _all = _unseen = false;
        _cat = allCategory;
        _sort = _Sort.added;
        _genre = null;
        _years = null;
        _rating = 0;
      });

  Widget _phone(AppState app, Shelfful s, bool grid) {
    final top = topOf(context) + 6;
    return PopScope(
      canPop: !grid,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _home();
      },
      child: Stack(children: [
        Positioned.fill(
          child: grid
              ? Padding(
                  padding: EdgeInsets.only(top: top + 54),
                  child: Column(children: [_filters(), Expanded(child: _grid(app, s))]))
              : _rows(app, s),
        ),
        PositionedDirectional(
          top: top,
          start: padOf(context),
          child: Row(children: [
            grid
                ? RoundButton(Icons.arrow_back, 'رجوع', _home, color: C.raised, size: 44)
                : RoundButton(Icons.more_horiz_rounded, 'الأقسام والفلاتر', () => unawaited(_menu(s)), size: 44),
          ]),
        ),
      ]),
    );
  }

  Future<void> _menu(Shelfful s) async {
    final all = widget.kind == TitleKind.movie ? 'كل الأفلام' : 'كل المسلسلات';
    final id = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.panel,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .62,
        maxChildSize: .92,
        builder: (_, scroll) => ListView(
            controller: scroll,
            padding: EdgeInsets.only(bottom: 20 + MediaQuery.paddingOf(sheet).bottom),
            children: [
              ListTile(
                  leading: const Icon(Icons.tune_rounded, color: C.redText),
                  title: Text('$all والفلاتر', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('النوع، السنة، التقييم، والترتيب', style: TextStyle(color: C.muted, fontSize: 13)),
                  onTap: () => Navigator.pop(sheet, allCategory)),
              const Divider(height: 1, color: C.raised),
              for (final c in s.categories)
                ListTile(
                    title: Text(c.name),
                    trailing: const Icon(Icons.chevron_right_rounded, color: C.muted),
                    onTap: () => Navigator.pop(sheet, c.id)),
            ]),
      ),
    );
    if (id == null || !mounted) return;
    setState(() {
      _cat = id;
      _all = id == allCategory;
    });
  }

  /// Room at the start of the page, beside the categories on a computer.
  double get _start => Phone.of(context) ? padOf(context) : 28;

  Widget _filters() {
    final list = _filterList();
    if (Phone.of(context)) {
      return SizedBox(
        height: 48,
        child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: padOf(context), vertical: 2),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => Center(child: list[i])),
      );
    }
    return Padding(
        padding: EdgeInsets.fromLTRB(28, 0, padOf(context), 8),
        child: Wrap(
            spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: list));
  }

  List<Widget> _filterList() => [
          DropPill<Genre?>(
              name: 'النوع',
              value: _genre,
              lit: _genre != null,
              options: {null: 'الكل', for (final g in genres) g: g.name},
              onPick: (v) => setState(() => _genre = v)),
          DropPill<(int, int)?>(
              name: 'السنة',
              value: _years,
              lit: _years != null,
              options: _yearChoices,
              onPick: (v) => setState(() => _years = v)),
          DropPill<int>(
              name: 'التقييم',
              value: _rating,
              lit: _rating > 0,
              options: const {0: 'الكل', 6: '6 وفوق', 7: '7 وفوق', 8: '8 وفوق'},
              onPick: (v) => setState(() => _rating = v)),
          Choice('ما شفته بس', on: _unseen, onTap: () => setState(() => _unseen = !_unseen)),
          DropPill<_Sort>(
              name: 'الترتيب',
              value: _sort,
              options: {for (final v in _Sort.values) v: v.label},
              onPick: (v) => setState(() => _sort = v)),
          if (_filtered)
            TextButton(
                onPressed: () => setState(() {
                      _genre = null;
                      _years = null;
                      _rating = 0;
                      _unseen = false;
                    }),
                child: const Text('شيل الفلاتر')),
        ];

  Widget _shelf(String title, List<Title> list, {bool ranked = false, String? badge, VoidCallback? onMore, bool exact = false}) {
    if (list.isEmpty) return const SizedBox.shrink();
    final w = posterWidth(context);
    return Shelf(
        title: title,
        onMore: onMore,
        inset: _start,
        height: w * 1.5,
        itemWidth: ranked ? w + rankWidth(context) : w,
        count: list.length,
        item: (c, i) => PosterCard(list[i], rank: ranked ? i + 1 : null, badge: badge, onTap: () => openTitle(c, list[i], exact: exact)));
  }

  Widget _rows(AppState app, Shelfful s) {
    final started = app.resumeItems.where((e) => e.$1.kind == widget.kind).toList();
    var trending = s.trending;
    if (app.prefs.on(Flag.onlyMine)) trending = trending.where((t) => t.available).toList();
    final phone = Phone.of(context);
    final hero = phone && app.prefs.on(Flag.hero) ? app.heroOf(widget.kind) : const <Title>[];
    return ListView.builder(
      padding: phone
          ? EdgeInsets.only(top: hero.isEmpty ? topOf(context) + 64 : 0, bottom: 30 + tabsOf(context))
          : const EdgeInsets.only(top: 10, bottom: 30),
      itemCount: 4 + s.categories.length,
      itemBuilder: (context, n) => switch (n - 1) {
        -1 => hero.isEmpty
            ? const SizedBox.shrink()
            : Padding(padding: const EdgeInsets.only(bottom: 14), child: HeroBanner(titles: hero)),
        0 => started.isEmpty ? const SizedBox.shrink() : ResumeShelf(items: started, inset: _start),
        1 => _shelf('مضاف حديثاً', s.newest.take(30).toList(),
            badge: phone ? 'جديد' : null, onMore: phone ? () => setState(() => _all = true) : null),
        2 => _shelf(trending.isNotEmpty ? 'الرائج هذا الأسبوع' : 'الأعلى تقييماً',
            (trending.isNotEmpty ? trending : s.top).take(20).toList(),
            ranked: app.prefs.on(Flag.ranks)),
        _ => () {
            final c = s.categories[n - 4];
            return _shelf(c.name, (s.inCategory[c.id] ?? const <Title>[]).take(24).toList(), exact: true,
                onMore: () => setState(() => _cat = c.id));
          }(),
      },
    );
  }

  Widget _grid(AppState app, Shelfful s) {
    final list = _list(app, s);
    final w = posterWidth(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(_start, 6, padOf(context), 0),
        child: Text('${s.categoryNames[_cat] ?? 'النتائج'} (${list.length})',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: headingOf(context)),
      ),
      Expanded(
        child: list.isEmpty
            ? const Center(child: Text('ماكو شي بهذي الاختيارات', style: TextStyle(color: C.muted)))
            : GridView.builder(
                key: ValueKey((_cat, _sort, _genre, _years, _rating, _unseen)),
                padding: EdgeInsets.fromLTRB(_start, 14, padOf(context), 40 + tabsOf(context)),
                gridDelegate: posterGrid(context, w),
                itemCount: list.length,
                itemBuilder: (c, i) => PosterCard(list[i], onTap: () => openTitle(c, list[i], exact: _cat != allCategory)),
              ),
      ),
    ]);
  }
}
