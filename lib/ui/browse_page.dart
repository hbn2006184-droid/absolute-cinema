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
    bool fits(Title t) =>
        (_cat == allCategory || t.categoryId == _cat) &&
        (_years == null || (t.year != null && t.year! >= _years!.$1 && t.year! <= _years!.$2)) &&
        t.rating >= _rating &&
        (_genre?.matches(app.about(t)) ?? true) &&
        (!_unseen || !app.watchedOf(t).all);
    return _made = s.titles.where(fits).toList()
      ..sort((a, b) => switch (_sort) {
            _Sort.added => b.added.compareTo(a.added),
            _Sort.rating => b.rating.compareTo(a.rating),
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

  Widget _shelf(String title, List<Title> list, {bool ranked = false, VoidCallback? onMore}) {
    if (list.isEmpty) return const SizedBox.shrink();
    final w = posterWidth(context);
    return Shelf(
        title: title,
        onMore: onMore,
        inset: _start,
        height: w * 1.5,
        itemWidth: ranked ? w + rankWidth(context) : w,
        count: list.length,
        item: (c, i) => PosterCard(list[i], rank: ranked ? i + 1 : null, onTap: () => openTitle(c, list[i])));
  }

  Widget _rows(AppState app, Shelfful s) {
    final started = app.resumeItems.where((e) => e.$1.kind == widget.kind).toList();
    var trending = s.trending;
    if (app.prefs.on(Flag.onlyMine)) trending = trending.where((t) => t.available).toList();
    return ListView.builder(
      padding: EdgeInsets.only(top: 10, bottom: 30 + tabsOf(context)),
      itemCount: 3 + s.categories.length,
      itemBuilder: (context, i) => switch (i) {
        0 => started.isEmpty ? const SizedBox.shrink() : ResumeShelf(items: started, inset: _start),
        1 => _shelf('مضاف حديثاً', s.newest.take(30).toList()),
        2 => _shelf(trending.isNotEmpty ? 'الرائج هذا الأسبوع' : 'الأعلى تقييماً',
            (trending.isNotEmpty ? trending : s.top).take(20).toList(),
            ranked: app.prefs.on(Flag.ranks)),
        _ => () {
            final c = s.categories[i - 3];
            return _shelf(c.name, s.titles.where((t) => t.categoryId == c.id).take(24).toList(),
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
                itemBuilder: (c, i) => PosterCard(list[i], onTap: () => openTitle(c, list[i])),
              ),
      ),
    ]);
  }
}
