import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import 'browse_page.dart';
import 'home_page.dart';
import 'live_page.dart';
import 'logo.dart';
import 'motion.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'widgets.dart';
import 'window.dart';

enum Section {
  home('الرئيسية', Icons.home_rounded),
  movies('أفلام', Icons.movie_rounded),
  series('مسلسلات', Icons.video_library_rounded),
  live('مباشر', Icons.sensors_rounded),
  search('بحث', Icons.search_rounded),
  settings('الإعدادات', Icons.tune_rounded);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;
  static final tabs = values.where((s) => s != settings).toList();
}

class Shell extends StatefulWidget {
  const Shell({super.key, this.start, this.settings = SettingsTab.account});

  /// The page to open on; the settings decide when this is null.
  final Section? start;
  final SettingsTab settings;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late Section _at = widget.start ??
      Section.values.byName(AppScope.read(context).prefs.get(Pick.startPage));
  void _go(Section s) => setState(() => _at = s);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final days = s.expiryNotice;
    if (s.firstLoad) return Scaffold(body: LibraryStatus(state: s));
    return Focus(
        autofocus: true,
        // By place on the keyboard, so these work while it is set to Arabic.
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          final ctrl = HardwareKeyboard.instance.isControlPressed;
          if (ctrl && e.physicalKey == PhysicalKeyboardKey.keyF) {
            _go(Section.search);
          } else if (ctrl && e.physicalKey == PhysicalKeyboardKey.comma) {
            _go(Section.settings);
          } else if (e.logicalKey == LogicalKeyboardKey.escape && AppWindow.full.value) {
            unawaited(AppWindow.setFull(false));
          } else {
            return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: Scaffold(
          body: Stack(children: [
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: motion(context, 200),
                child: KeyedSubtree(
                  key: ValueKey(_at),
                  child: switch (_at) {
                    Section.home =>
                      HomePage(onSection: (k) => _go(k == TitleKind.movie ? Section.movies : Section.series)),
                    Section.movies => const BrowsePage(kind: TitleKind.movie),
                    Section.series => const BrowsePage(kind: TitleKind.series),
                    Section.live => const LivePage(),
                    Section.search => const SearchPage(),
                    Section.settings => SettingsPage(start: widget.settings),
                  },
                ),
              ),
            ),
            Positioned(top: 0, left: 0, right: 0, child: _TopBar(at: _at, onGo: _go)),
            if (s.refreshing)
              const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
            if (_at != Section.settings && s.updates.ready != null && !s.updates.hushed)
              _Notice('نسخة \u2066${s.updates.ready}\u2069 جاهزة${s.updates.notes.isEmpty ? '' : '. ${s.updates.notes}'}', [
                TextButton(onPressed: s.updates.hush, child: const Text('بعدين')),
                const SizedBox(width: 8),
                Btn('حدّث هسه', () => unawaited(AppWindow.update(s.updates)), height: 44),
              ])
            else if (days != null && _at != Section.settings)
              _Notice(expiryText(days), [TextButton(onPressed: s.hushExpiry, child: const Text('ذكرني باچر'))]),
          ]),
        ),
    );
  }
}

/// One line at the bottom of the page, with what can be done about it.
class _Notice extends StatelessWidget {
  const _Notice(this.text, this.actions);
  final String text;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Positioned(
        bottom: 20,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsetsDirectional.fromSTEB(22, 10, 10, 10),
            decoration: BoxDecoration(
                color: C.raised,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 24)]),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600))),
              const SizedBox(width: 18),
              ...actions,
            ]),
          ),
        ),
      );
}

String expiryText(int days) => switch (days) {
      <= 0 => 'اشتراكك منتهي',
      1 => 'اشتراكك ينتهي خلال يوم',
      2 => 'باقي يومين على انتهاء اشتراكك',
      <= 10 => 'باقي $days أيام على انتهاء اشتراكك',
      _ => 'باقي $days يوم على انتهاء اشتراكك',
    };

class _TopBar extends StatelessWidget {
  const _TopBar({required this.at, required this.onGo});
  final Section at;
  final void Function(Section) onGo;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final labels = box.maxWidth >= 820;
        Widget tab(Section x) {
          final on = x == at;
          return Semantics(
            selected: on,
            child: Lift(
              radius: 22,
              scale: 1.04,
              child: TextButton(
                onPressed: () => onGo(x),
                style: TextButton.styleFrom(
                  backgroundColor: on ? C.red : Colors.transparent,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(46, 44),
                  padding: EdgeInsets.symmetric(horizontal: labels ? 20 : 10),
                  shape: const StadiumBorder(),
                ),
                child: labels
                    ? Text(x.label,
                        style: TextStyle(
                            fontFamily: 'Alexandria', fontWeight: on ? FontWeight.w700 : FontWeight.w500, fontSize: 16))
                    : Icon(x.icon, size: 20, semanticLabel: x.label),
              ),
            ),
          );
        }

        return Container(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE60A0A0C), C.clear])),
          padding: const EdgeInsets.fromLTRB(pagePad, 16, pagePad, 16),
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  button: true,
                  label: 'الرئيسية',
                  child: Lift(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onGo(Section.home),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Logo(width: 42),
                          if (box.maxWidth >= 1120) ...const [
                            SizedBox(width: 12),
                            Text(appName,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          ],
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: const Color(0xD90A0A0C), borderRadius: BorderRadius.circular(28)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [for (final x in Section.tabs) tab(x)]),
            ),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (Platform.isWindows || Art.testPicture != null) ...[
                    ValueListenableBuilder<bool>(
                      valueListenable: AppWindow.full,
                      builder: (_, full, __) => RoundButton(
                          full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                          full ? 'صغّر الشاشة (F11)' : 'ملء الشاشة (F11)',
                          () => unawaited(AppWindow.toggle()),
                          color: at == Section.home ? C.glass : const Color(0xFF232327)),
                    ),
                    const SizedBox(width: 12),
                  ],
                  RoundButton(Section.settings.icon, Section.settings.label, () => onGo(Section.settings),
                    color: switch (at) {
                      Section.settings => C.text,
                      Section.home => C.glass,
                      _ => const Color(0xFF232327),
                    },
                    iconColor: at == Section.settings ? C.bg : Colors.white),
                ]),
              ),
            ),
          ]),
        );
      });
}
