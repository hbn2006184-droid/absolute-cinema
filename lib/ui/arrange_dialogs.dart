import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/grouping.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'widgets.dart';

void _show(BuildContext context, Widget panel) => unawaited(showDialog<void>(
    context: context,
    builder: (_) => Dialog(child: SizedBox(width: 560, height: 680, child: panel))));

void showRowSettings(BuildContext context) => _show(context, const _RowsPanel());
void showCategorySettings(BuildContext context) => _show(context, const CategoriesPanel());

class _Head extends StatelessWidget {
  const _Head(this.title, this.note);
  final String title, note;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(26, 20, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          Text(note, style: const TextStyle(color: C.muted)),
        ]),
      );
}

class _RowsPanel extends StatelessWidget {
  const _RowsPanel();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Head('رتّب الرئيسية', 'اسحب الصف حتى تغير مكانه، وشيل الصح حتى تخفيه'),
      Expanded(
        child: ReorderableListView(
          padding: const EdgeInsets.all(14),
          onReorder: (from, to) {
            final list = [...s.rowOrder];
            final r = list.removeAt(from);
            list.insert(to > from ? to - 1 : to, r);
            s.setRows(list, s.hiddenRows);
          },
          children: [
            for (final r in s.rowOrder)
              CheckboxListTile(
                key: ValueKey(r),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(r.label),
                value: !s.hiddenRows.contains(r),
                onChanged: (on) =>
                    s.setRows(s.rowOrder, on ?? true ? ({...s.hiddenRows}..remove(r)) : {...s.hiddenRows, r}),
              ),
          ],
        ),
      ),
    ]);
  }
}

/// Hides and reorders the source's categories. Changes apply when the panel closes.
class CategoriesPanel extends StatefulWidget {
  const CategoriesPanel({super.key});
  @override
  State<CategoriesPanel> createState() => _CategoriesPanelState();
}

class _CategoriesPanelState extends State<CategoriesPanel> {
  static const _kinds = {'live': 'القنوات', 'movie': 'الأفلام', 'series': 'المسلسلات'};
  late final AppState _app = AppScope.read(context);
  late final _lists = {for (final k in _kinds.keys) k: [..._app.orderedCategories(k)]};
  late final _hidden = {for (final k in _kinds.keys) k: {..._app.hiddenCategories(k)}};
  final _changed = <String>{};
  String _kind = 'live', _find = '';

  @override
  void dispose() {
    final jobs = [
      for (final k in _changed) (k, [for (final c in _lists[k]!) c.id], _hidden[k]!),
    ];
    if (jobs.isNotEmpty) {
      unawaited(Future(() async {
        for (final (k, order, hidden) in jobs) {
          await _app.arrangeCategories(k, order, hidden);
        }
      }));
    }
    super.dispose();
  }

  void _edit(void Function() what) => setState(() {
        what();
        _changed.add(_kind);
      });

  @override
  Widget build(BuildContext context) {
    final all = _lists[_kind]!, hidden = _hidden[_kind]!;
    final q = loose(_find.trim());
    final list = q.isEmpty ? all : all.where((c) => loose(c.name).contains(q)).toList();
    Widget row(Category c) => CheckboxListTile(
          key: ValueKey(c.id),
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          value: !hidden.contains(c.id),
          onChanged: (on) => _edit(() => on ?? true ? hidden.remove(c.id) : hidden.add(c.id)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Head('إخفاء وترتيب الأقسام', 'شيل الصح حتى يختفي القسم وكل اللي بيه. اسحب حتى ترتب'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in _kinds.entries)
            Choice(e.value, on: _kind == e.key, onTap: () => setState(() => _kind = e.key)),
          TextButton(
              onPressed: () => _edit(() => list.every((c) => !hidden.contains(c.id))
                  ? hidden.addAll(list.map((c) => c.id))
                  : hidden.removeAll(list.map((c) => c.id))),
              child: Text(list.every((c) => !hidden.contains(c.id)) ? 'أخفِ الكل' : 'أظهر الكل')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        child: TextField(
            onChanged: (v) => setState(() => _find = v),
            decoration: const InputDecoration(
                hintText: 'دوّر على قسم', isDense: true, prefixIcon: Icon(Icons.search, color: C.muted))),
      ),
      Expanded(
        child: q.isNotEmpty
            ? ListView.builder(
                padding: const EdgeInsets.all(14), itemCount: list.length, itemBuilder: (_, i) => row(list[i]))
            : ReorderableListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: all.length,
                onReorder: (from, to) =>
                    _edit(() => all.insert(to > from ? to - 1 : to, all.removeAt(from))),
                itemBuilder: (_, i) => row(all[i]),
              ),
      ),
    ]);
  }
}
