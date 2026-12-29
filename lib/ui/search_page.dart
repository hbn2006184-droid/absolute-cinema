import 'dart:async';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'widgets.dart';

/// Opens the search box over whatever page the viewer is on.
Future<void> openSearch(BuildContext context) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق البحث',
      barrierColor: const Color(0xB3000000),
      transitionDuration: motion(context, 160),
      transitionBuilder: (_, a, __, child) => FadeTransition(
          opacity: a,
          child: SlideTransition(
              position: Tween(begin: const Offset(0, -.03), end: Offset.zero)
                  .animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
              child: child)),
      pageBuilder: (_, __, ___) => const SearchPanel(),
    );

enum _Part {
  movies('أفلام'),
  series('مسلسلات'),
  channels('قنوات'),
  people('ممثلين ومخرجين');

  const _Part(this.label);
  final String label;
}

/// The search box, with what it finds listed right under it.
class SearchPanel extends StatefulWidget {
  const SearchPanel({super.key, this.start = ''});
  final String start;
  @override
  State<SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<SearchPanel> {
  late final _text = TextEditingController(text: widget.start);
  Timer? _typing;
  String _q = '';
  List<Title> _titles = const [];
  List<ChannelGroup> _channels = const [];
  List<Person> _people = const [];
  final _open = <_Part>{};

  @override
  void initState() {
    super.initState();
    if (widget.start.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _run(widget.start));
  }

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
      _open.clear();
      _titles = _q.isEmpty ? const [] : s.searchTitles(q);
      _channels = _q.isEmpty ? const [] : s.searchChannels(q);
      _people = const [];
    });
    unawaited(_online(_q));
  }

  /// People, and titles known by another name or language, arrive a moment later.
  Future<void> _online(String q) async {
    final (people, titles) = await AppScope.read(context).searchOnline(q);
    if (!mounted || q != _q || (people.isEmpty && titles.isEmpty)) return;
    final have = {for (final t in _titles) t.key};
    setState(() {
      _people = people;
      _titles = [..._titles, ...titles.where((t) => !have.contains(t.key))];
    });
  }

  void _title(Title t) => openTitle(context, t);
  void _channel(int i) => unawaited(openChannel(context, _channels, i));

  /// Enter opens the first thing found.
  void _first(String text) {
    _typing?.cancel();
    if (text.trim() != _q) _run(text);
    if (_q.isEmpty) return;
    final t = _titles.where((t) => t.kind == TitleKind.movie).firstOrNull ?? _titles.firstOrNull;
    if (t != null) {
      _title(t);
    } else if (_channels.isNotEmpty) {
      _channel(0);
    }
  }

  Widget _row({required Widget picture, required String name, String note = '', Title? rated, bool seen = false,
          required VoidCallback onTap}) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: Row(children: [
            picture,
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                if (note.isNotEmpty)
                  Text(note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 1.6, color: C.muted)),
              ]),
            ),
            if (seen)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 12),
                child: Icon(Icons.check_circle_rounded, size: 20, color: C.bright, semanticLabel: 'شفته'),
              ),
            if (rated != null)
              Rated(rated, (_, rating, imdb) => Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.star_rounded, size: 18, color: Color(0xFFF2C230)),
                      const SizedBox(width: 3),
                      Text(rating.toStringAsFixed(1), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ]),
                  )),
          ]),
        ),
      );

  Widget _picture(String url, {double width = 44, double height = 64, double radius = 6}) => SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: url.isEmpty ? const ColoredBox(color: C.raised) : Art(url)));

  Widget _titleRow(AppState s, Title t) => _row(
      picture: _picture(t.poster),
      name: t.name,
      note: [if (t.year != null) '${t.year}', s.shelf(t.kind).categoryNames[t.categoryId] ?? '']
          .where((x) => x.isNotEmpty)
          .join('، '),
      rated: t,
      seen: s.watchedOf(t).all,
      onTap: () => _title(t));

  /// A few of each kind first, and the rest when asked for.
  List<Widget> _part(_Part p, int count, Widget Function(int) row) {
    if (count == 0) return const [];
    final shown = _open.contains(p) ? count : (count > 5 ? 4 : count);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
        child: Text(p.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.muted)),
      ),
      for (var i = 0; i < shown; i++) row(i),
      if (shown < count)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: TextButton(onPressed: () => setState(() => _open.add(p)), child: Text('عرض الكل ($count)')),
          ),
        ),
    ];
  }

  Widget _results(AppState s) {
    final movies = _titles.where((t) => t.kind == TitleKind.movie).toList();
    final series = _titles.where((t) => t.kind == TitleKind.series).toList();
    final rows = [
      ..._part(_Part.movies, movies.length, (i) => _titleRow(s, movies[i])),
      ..._part(_Part.series, series.length, (i) => _titleRow(s, series[i])),
      ..._part(
          _Part.channels,
          _channels.length,
          (i) => _row(
              picture: _picture(_channels[i].logo, width: 64, height: 44),
              name: _channels[i].name,
              note: 'مباشر',
              onTap: () => _channel(i))),
      ..._part(
          _Part.people,
          _people.length,
          (i) => _row(
              picture: _picture(_people[i].photo, width: 52, height: 52, radius: 26),
              name: _people[i].name,
              note: _people[i].role,
              onTap: () => openPerson(context, _people[i]))),
    ];
    if (rows.isEmpty) {
      return Padding(
          padding: const EdgeInsets.all(28),
          child: Text('ما لكينا شي عن "$_q"', textAlign: TextAlign.center, style: const TextStyle(color: C.muted)));
    }
    return ListView.builder(
        key: ValueKey(_q),
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 14),
        itemCount: rows.length,
        itemBuilder: (_, i) => rows[i]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const none = OutlineInputBorder(borderSide: BorderSide.none);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: Phone.of(context)
            ? EdgeInsets.fromLTRB(10, topOf(context) + 6, 10, 10 + MediaQuery.viewInsetsOf(context).bottom)
            : const EdgeInsets.fromLTRB(20, 84, 20, 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Material(
            color: C.panel,
            elevation: 24,
            shadowColor: Colors.black,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(16),
            child: AnimatedSize(
              duration: motion(context, 160),
              alignment: Alignment.topCenter,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: _text,
                  autofocus: true,
                  style: TextStyle(fontSize: Phone.of(context) ? 17 : 19),
                  onChanged: (v) {
                    _typing?.cancel();
                    _typing = Timer(const Duration(milliseconds: 220), () => _run(v));
                  },
                  onSubmitted: _first,
                  decoration: InputDecoration(
                    filled: false,
                    border: none,
                    enabledBorder: none,
                    focusedBorder: none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 21),
                    hintText: 'فلم، مسلسل، قناة، أو ممثل',
                    prefixIcon: const Padding(
                        padding: EdgeInsetsDirectional.only(start: 20, end: 14),
                        child: Icon(Icons.search_rounded, color: C.muted)),
                    suffixIcon: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: IconButton(
                          tooltip: 'إغلاق',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded, color: C.muted)),
                    ),
                  ),
                ),
                if (_q.isNotEmpty) ...[
                  const Divider(height: 1, thickness: 1, color: C.raised),
                  Flexible(child: _results(s)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
