import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'browse_page.dart';
import 'home_page.dart';
import 'live_page.dart';
import 'search_page.dart';
import 'settings_dialog.dart';
import 'widgets.dart';

enum Section {
  home('الرئيسية', Icons.home_rounded),
  movies('أفلام', Icons.movie_rounded),
  series('مسلسلات', Icons.video_library_rounded),
  live('مباشر', Icons.sensors_rounded),
  search('بحث', Icons.search_rounded);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

class Shell extends StatefulWidget {
  const Shell({super.key, this.start = Section.home});
  final Section start;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late Section _at = widget.start;
  void _go(Section s) => setState(() => _at = s);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => _go(Section.search)},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(children: [
            Positioned.fill(
              child: switch (_at) {
                Section.home =>
                  HomePage(onSection: (k) => _go(k == TitleKind.movie ? Section.movies : Section.series)),
                Section.movies => const BrowsePage(key: ValueKey('movies'), kind: TitleKind.movie),
                Section.series => const BrowsePage(key: ValueKey('series'), kind: TitleKind.series),
                Section.live => const LivePage(),
                Section.search => const SearchPage(),
              },
            ),
            Positioned(top: 0, left: 0, right: 0, child: _TopBar(at: _at, onGo: _go)),
            if (s.refreshing)
              const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator(minHeight: 2)),
          ]),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.at, required this.onGo});
  final Section at;
  final void Function(Section) onGo;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(builder: (context, box) {
      final labels = box.maxWidth >= 760;
      Widget tab(Section x) => Semantics(
            selected: x == at,
            child: TextButton(
              onPressed: () => onGo(x),
              style: TextButton.styleFrom(
                backgroundColor: x == at ? accent : Colors.transparent,
                foregroundColor: x == at ? C.onAccent : C.text,
                minimumSize: const Size(46, 46),
                padding: EdgeInsets.symmetric(horizontal: labels ? 16 : 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(x.icon, size: 20, semanticLabel: labels ? null : x.label),
                if (labels) ...[
                  const SizedBox(width: 8),
                  Text(x.label, style: const TextStyle(fontFamily: 'Alexandria', fontWeight: FontWeight.w600, fontSize: 15)),
                ],
              ]),
            ),
          );
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
        child: Row(children: [
          Expanded(
            child: box.maxWidth >= 1000
                ? const Text(appName,
                    style: TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 12)]))
                : const SizedBox.shrink(),
          ),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: const Color(0xF21E222C), borderRadius: BorderRadius.circular(18)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [for (final x in Section.values) tab(x)]),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: RoundButton(Icons.settings_rounded, 'الإعدادات', () => showSettings(context)),
            ),
          ),
        ]),
      );
    });
  }
}
