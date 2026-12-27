import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'player_page.dart';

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

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.visible;
    return Scaffold(
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 860;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 18, 28, 14),
            child: Row(children: [
              if (wide) ...[
                const Text(appName, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                const SizedBox(width: 32),
              ],
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: TextField(
                      onChanged: _onSearch,
                      decoration: const InputDecoration(
                          hintText: 'ابحث عن قناة', prefixIcon: Icon(Icons.search, color: C.muted), isDense: true),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _Menu(state: s),
            ]),
          ),
          if (s.refreshing) const LinearProgressIndicator(minHeight: 2),
          if (s.refreshError != null && s.groups.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
              child: Text('هاي آخر نسخة محفوظة من القنوات. ${s.refreshError}',
                  style: const TextStyle(color: Color(0xFFF2C46B), fontSize: 13)),
            ),
          if (!wide) SizedBox(height: 56, child: _Categories(state: s, horizontal: true)),
          Expanded(
            child: Row(children: [
              if (wide) SizedBox(width: 250, child: _Categories(state: s, horizontal: false)),
              Expanded(child: _grid(s, list)),
            ]),
          ),
        ]);
      }),
    );
  }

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
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 380, mainAxisExtent: 138, crossAxisSpacing: 14, mainAxisSpacing: 14),
      itemCount: list.length,
      itemBuilder: (context, i) => _ChannelCard(
        key: ValueKey(list[i].key),
        group: list[i],
        favorite: s.favorites.contains(list[i].key),
        onOpen: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => PlayerPage(state: s, groups: list, index: i))),
        onFavorite: () => s.toggleFavorite(list[i]),
      ),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'الإعدادات',
        icon: const Icon(Icons.tune),
        onSelected: (v) async {
          if (v == 'refresh') await state.refresh();
          if (v == 'dead') state.toggleShowDead();
          if (v.startsWith('c')) state.setAccent(int.parse(v.substring(1)));
          if (v == 'out' && context.mounted) {
            final yes = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('تطلع من هذا الاشتراك؟'),
                content: const Text('تنمسح بيانات الدخول من الجهاز. المفضلة تبقى إذا رجعت لنفس الاشتراك.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('اطلع')),
                ],
              ),
            );
            if (yes ?? false) await state.signOut();
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'refresh', child: Text('تحديث القنوات')),
          CheckedPopupMenuItem(value: 'dead', checked: state.showDead, child: const Text('إظهار القنوات الميتة')),
          const PopupMenuDivider(),
          for (final (i, name) in const ['برتقالي', 'أزرق', 'بنفسجي', 'أحمر'].indexed)
            PopupMenuItem(
              value: 'c$i',
              child: Row(children: [
                Icon(state.accentIndex == i ? Icons.check_circle : Icons.circle, color: C.accents[i], size: 20),
                const SizedBox(width: 12),
                Text(name),
              ]),
            ),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'out', child: Text('تغيير الاشتراك')),
        ],
      );
}

class _Categories extends StatelessWidget {
  const _Categories({required this.state, required this.horizontal});
  final AppState state;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final items = [
      const Category(allCategory, 'كل القنوات'),
      const Category(favoritesCategory, 'المفضلة'),
      const Category(recentsCategory, 'شوهد مؤخراً'),
      ...state.categories,
    ];
    return ListView.builder(
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      padding: horizontal ? const EdgeInsets.symmetric(horizontal: 20) : const EdgeInsets.fromLTRB(8, 8, 20, 24),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final on = items[i].id == state.category;
        return Padding(
          padding: const EdgeInsets.all(3),
          child: Material(
            color: on ? C.raised : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => state.selectCategory(items[i].id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                alignment: horizontal ? Alignment.center : AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(items[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: on ? C.text : C.muted, fontWeight: FontWeight.w500)),
              ),
            ),
          ),
        );
      },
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
