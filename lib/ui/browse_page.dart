import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'home_page.dart';
import 'open.dart';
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

/// Movies or series: rows for everything, a grid for one category.
class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, required this.kind});
  final TitleKind kind;
  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  String _cat = allCategory;
  _Sort _sort = _Sort.added;
  (Object, String, _Sort)? _madeFor;
  List<Title> _made = const [];

  List<Title> _list(Shelfful s) {
    final key = (s.titles as Object, _cat, _sort);
    if (_madeFor == key) return _made;
    _madeFor = key;
    return _made = s.titles.where((t) => t.categoryId == _cat).toList()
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
    return SideLayout(
      title: movie ? 'أفلام' : 'مسلسلات',
      selected: _cat,
      items: [Category(allCategory, movie ? 'كل الأفلام' : 'كل المسلسلات'), ...s.categories],
      onSelect: (id) => setState(() => _cat = id),
      child: _cat == allCategory ? _rows(app, s) : _grid(s),
    );
  }

  Widget _shelf(String title, List<Title> list, {bool ranked = false, VoidCallback? onMore}) => list.isEmpty
      ? const SizedBox.shrink()
      : Shelf(
          title: title,
          onMore: onMore,
          inset: 24,
          height: 234,
          itemWidth: ranked ? 220 : 156,
          count: list.length,
          item: (c, i) => PosterCard(list[i], rank: ranked ? i + 1 : null, onTap: () => openTitle(c, list[i])));

  Widget _rows(AppState app, Shelfful s) {
    final started = app.resumeItems.where((e) => e.$1.kind == widget.kind).toList();
    final trending = s.trending.isNotEmpty;
    return ListView.builder(
      padding: const EdgeInsets.only(top: 6, bottom: 30),
      itemCount: 3 + s.categories.length,
      itemBuilder: (context, i) => switch (i) {
        0 => started.isEmpty ? const SizedBox.shrink() : ResumeShelf(items: started, inset: 24),
        1 => _shelf('مضاف حديثاً', s.newest.take(30).toList()),
        2 => _shelf(trending ? 'الرائج هذا الأسبوع' : 'الأعلى تقييماً',
            (trending ? s.trending : s.top).take(20).toList(),
            ranked: true),
        _ => () {
            final c = s.categories[i - 3];
            return _shelf(c.name, s.titles.where((t) => t.categoryId == c.id).take(24).toList(),
                onMore: () => setState(() => _cat = c.id));
          }(),
      },
    );
  }

  Widget _grid(Shelfful s) {
    final list = _list(s);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Row(children: [
          Expanded(
              child: Text('${s.categoryNames[_cat] ?? ''} (${list.length})',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: heading)),
          PopupMenuButton<_Sort>(
            tooltip: 'الترتيب',
            initialValue: _sort,
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => [for (final v in _Sort.values) PopupMenuItem(value: v, child: Text(v.label))],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(12)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_sort.label),
                const SizedBox(width: 6),
                const Icon(Icons.expand_more, size: 20),
              ]),
            ),
          ),
        ]),
      ),
      Expanded(
        child: list.isEmpty
            ? const Center(child: Text('هذا القسم فارغ', style: TextStyle(color: C.muted)))
            : GridView.builder(
                key: ValueKey((_cat, _sort)),
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 32),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 180, childAspectRatio: 2 / 3, crossAxisSpacing: 14, mainAxisSpacing: 14),
                itemCount: list.length,
                itemBuilder: (c, i) => PosterCard(list[i], onTap: () => openTitle(c, list[i])),
              ),
      ),
    ]);
  }
}
