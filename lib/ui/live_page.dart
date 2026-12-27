import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'side_list.dart';
import 'widgets.dart';

class LivePage extends StatefulWidget {
  const LivePage({super.key});
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _onSearch(String text) {
    _typing?.cancel();
    final s = AppScope.read(context);
    _typing = Timer(const Duration(milliseconds: 220), () => s.search(text));
  }

  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.visible;
    return SideLayout(
      title: 'مباشر',
      selected: s.category,
      items: [
        const Category(allCategory, 'كل القنوات'),
        const Category(favoritesCategory, 'المفضلة'),
        const Category(recentsCategory, 'شوهد مؤخراً'),
        ...s.categories,
      ],
      onSelect: s.selectCategory,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Row(children: [
            Choice('بطاقات', on: !_table, onTap: () => setState(() => _table = false)),
            const SizedBox(width: 8),
            Choice('جدول البرامج', on: _table, onTap: () => setState(() => _table = true)),
            const SizedBox(width: 16),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: TextField(
                    onChanged: _onSearch,
                    decoration: const InputDecoration(
                        hintText: 'ابحث عن قناة', prefixIcon: Icon(Icons.search, color: C.muted), isDense: true),
                  ),
                ),
              ),
            ),
          ]),
        ),
        Expanded(child: _table && list.isNotEmpty ? _guideTable(list) : _grid(s, list)),
      ]),
    );
  }

  Widget _guideTable(List<ChannelGroup> list) => ListView.builder(
        key: const ValueKey('guide'),
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 30),
        itemExtent: 74,
        itemCount: list.length,
        itemBuilder: (context, i) =>
            _GuideRow(key: ValueKey(list[i].key), group: list[i], onOpen: () => openChannel(context, list, i)),
      );

  Widget _grid(AppState s, List<ChannelGroup> list) {
    if (s.groups.isEmpty) {
      return Center(
        child: s.refreshing
            ? const Text('دننزل قنواتك، أول مرة تاخذ شوية', style: TextStyle(color: C.muted))
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(s.refreshError ?? 'ماكو قنوات مباشرة بهذا الاشتراك'),
                const SizedBox(height: 14),
                FilledButton(onPressed: s.refresh, child: const Text('جرب مرة ثانية')),
              ]),
      );
    }
    if (list.isEmpty) {
      return Center(
        child: Text(
          s.query.trim().isNotEmpty
              ? 'ماكو قناة بهذا الاسم هنا'
              : s.category == favoritesCategory
                  ? 'اضغط القلب على أي قناة حتى تطلع هنا'
                  : 'ماكو قنوات هنا بعد',
          style: const TextStyle(color: C.muted),
        ),
      );
    }
    return GridView.builder(
      key: ValueKey(s.category),
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 32),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 380, mainAxisExtent: 138, crossAxisSpacing: 14, mainAxisSpacing: 14),
      itemCount: list.length,
      itemBuilder: (context, i) => _ChannelCard(
        key: ValueKey(list[i].key),
        group: list[i],
        favorite: s.favorites.contains(list[i].key),
        onOpen: () => openChannel(context, list, i),
        onFavorite: () => s.toggleFavorite(list[i]),
      ),
    );
  }
}

class _GuideRow extends StatefulWidget {
  const _GuideRow({super.key, required this.group, required this.onOpen});
  final ChannelGroup group;
  final VoidCallback onOpen;
  @override
  State<_GuideRow> createState() => _GuideRowState();
}

class _GuideRowState extends State<_GuideRow> {
  List<Programme>? _guide;
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    _settled = Timer(const Duration(milliseconds: 400), () async {
      final list = await AppScope.read(context).guide(widget.group);
      if (mounted) setState(() => _guide = list);
    });
  }

  @override
  void dispose() {
    _settled?.cancel();
    super.dispose();
  }

  String _clock(DateTime t) => '${t.hour}:${'${t.minute}'.padLeft(2, '0')}';

  Widget _cell(Color color, Widget child) => Container(
        margin: const EdgeInsetsDirectional.only(start: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        alignment: AlignmentDirectional.centerStart,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final list = (_guide ?? const <Programme>[]).take(4).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 190,
          child: Tappable(
            label: 'قناة ${widget.group.name}',
            onTap: widget.onOpen,
            child: Container(
              color: cardColor(widget.group.key),
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(widget.group.name,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        ),
        if (list.isEmpty)
          Expanded(
              child: _cell(
                  C.panel,
                  Text(_guide == null ? '' : 'ماكو جدول لهذه القناة', style: const TextStyle(color: C.muted)))),
        for (final (i, p) in list.indexed)
          Expanded(
            // Width follows the length, within limits that keep the text readable.
            flex: p.end.difference(i == 0 ? now : p.start).inMinutes.clamp(25, 120),
            child: _cell(
              i == 0 ? C.raised : C.panel,
              Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i == 0 ? 'هسه، لحد ${_clock(p.end)}' : _clock(p.start),
                    maxLines: 1, style: const TextStyle(fontSize: 12, color: C.muted)),
                Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _ChannelCard extends StatefulWidget {
  const _ChannelCard(
      {super.key, required this.group, required this.favorite, required this.onOpen, required this.onFavorite});
  final ChannelGroup group;
  final bool favorite;
  final VoidCallback onOpen, onFavorite;
  @override
  State<_ChannelCard> createState() => _ChannelCardState();
}

class _ChannelCardState extends State<_ChannelCard> {
  List<Programme> _guide = const [];
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    // Only ask for the guide once the card stays on screen, not while scrolling past.
    _settled = Timer(const Duration(milliseconds: 600), () async {
      final list = await AppScope.read(context).guide(widget.group);
      if (mounted) setState(() => _guide = list);
    });
  }

  @override
  void dispose() {
    _settled?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final now = _guide.firstOrNull;
    final next = _guide.length > 1 ? _guide[1] : null;
    return Material(
      color: cardColor(g.key),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            if (g.logo.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 14),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: Image.network(g.logo,
                      cacheWidth: 160,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(Icons.live_tv, size: 30)),
                ),
              ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(g.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: widget.favorite ? 'شيل من المفضلة' : 'أضف للمفضلة',
                    onPressed: widget.onFavorite,
                    icon: Icon(widget.favorite ? Icons.favorite : Icons.favorite_border, size: 20),
                  ),
                ]),
                if (now != null) ...[
                  Text(now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                  const SizedBox(height: 7),
                  LinearProgressIndicator(
                      value: now.progress(DateTime.now()), color: C.text, backgroundColor: C.bg, minHeight: 4),
                ],
                const Spacer(),
                Text(
                  next != null ? 'بعده: ${next.title}' : g.variants.map((v) => v.quality.label).toSet().join('  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: C.text),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
