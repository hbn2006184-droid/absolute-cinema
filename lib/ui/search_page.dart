import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/genres.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'widgets.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  Timer? _typing;
  String _q = '';
  List<Title> _titles = const [];
  List<ChannelGroup> _channels = const [];

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _run(String q) {
    if (!mounted) return;
    final s = AppScope.read(context);
    setState(() {
      _q = q.trim();
      _titles = s.searchTitles(q);
      _channels = s.searchChannels(q);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 100),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(pagePad, 0, pagePad, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: TextField(
                controller: _text,
                autofocus: true,
                style: const TextStyle(fontSize: 18),
                onChanged: (v) {
                  _typing?.cancel();
                  _typing = Timer(const Duration(milliseconds: 260), () => _run(v));
                },
                decoration: InputDecoration(
                  hintText: 'اسم فلم أو مسلسل أو قناة، أو مثلاً: فلم رعب جديد مترجم',
                  prefixIcon: const Icon(Icons.search, color: C.muted),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'امسح',
                          onPressed: () {
                            _text.clear();
                            _run('');
                          },
                          icon: const Icon(Icons.close)),
                ),
              ),
            ),
          ),
          Expanded(child: _q.isEmpty ? _genres() : _results()),
        ]),
      );

  Widget _genres() => GridView.builder(
        padding: const EdgeInsets.fromLTRB(pagePad, 0, pagePad, 30),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 300, mainAxisExtent: 116, crossAxisSpacing: 14, mainAxisSpacing: 14),
        itemCount: genres.length,
        itemBuilder: (_, i) => Tappable(
          label: genres[i].name,
          onTap: () {
            final word = genres[i].name.split(' ').first;
            _text.text = word;
            _run(word);
          },
          child: Container(
            color: C.cards[i % C.cards.length],
            alignment: AlignmentDirectional.bottomStart,
            padding: const EdgeInsets.all(18),
            child: Text(genres[i].name, style: heading),
          ),
        ),
      );

  Widget _posters(TitleKind k, String name) {
    final list = _titles.where((t) => t.kind == k).toList();
    return list.isEmpty
        ? const SizedBox.shrink()
        : Shelf(
            title: name,
            height: 234,
            itemWidth: 156,
            count: list.length,
            item: (c, i) => PosterCard(list[i], onTap: () => openTitle(c, list[i])));
  }

  Widget _results() => _titles.isEmpty && _channels.isEmpty
      ? Center(child: Text('ما لقينا شي عن "$_q"', style: const TextStyle(color: C.muted)))
      : ListView(key: ValueKey(_q), children: [
          _posters(TitleKind.movie, 'أفلام'),
          _posters(TitleKind.series, 'مسلسلات'),
          if (_channels.isNotEmpty)
            Shelf(
                title: 'قنوات',
                height: 136,
                itemWidth: 216,
                count: _channels.length,
                item: (c, i) => ChannelTile(_channels[i], onTap: () => openChannel(c, _channels, i))),
        ]);
}
