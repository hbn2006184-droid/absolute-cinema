import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import 'browse_page.dart';
import 'first_run.dart' show Avatar;
import 'home_page.dart';
import 'live_page.dart';
import 'logo.dart';
import 'motion.dart';
import 'notice.dart';
import 'phone.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'widgets.dart';
import 'window.dart';

enum Section {
  home('الرئيسية', Icons.home_rounded),
  movies('أفلام', Icons.movie_rounded),
  series('مسلسلات', Icons.video_library_rounded),
  live('مباشر', Icons.sensors_rounded),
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
            unawaited(openSearch(context));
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
                    Section.settings => SettingsPage(start: widget.settings, onBack: () => _go(Section.home)),
                  },
                ),
              ),
            ),
            if (!Phone.of(context))
              Positioned(top: 0, left: 0, right: 0, child: _TopBar(at: _at, onGo: _go))
            else ...[
              if (_at != Section.settings)
                Positioned(top: 0, left: 0, right: 0, child: _PhoneTop(at: _at, onSettings: () => _go(Section.settings))),
              Positioned(bottom: 0, left: 0, right: 0, child: _PhoneTabs(at: _at, onGo: _go)),
            ],
            if (s.refreshing)
              const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
            if (_at != Section.settings && UpdateNotice.due(s))
              const UpdateNotice()
            else if (days != null && _at != Section.settings)
              Notice(expiryText(days), [TextButton(onPressed: s.hushExpiry, child: const Text('ذكرني باچر'))]),
          ]),
        ),
    );
  }
}

String expiryText(int days) => switch (days) {
      <= 0 => 'اشتراكك منتهي',
      1 => 'اشتراكك ينتهي خلال يوم',
      2 => 'باقي يومين على انتهاء اشتراكك',
      <= 10 => 'باقي $days أيام على انتهاء اشتراكك',
      _ => 'باقي $days يوم على انتهاء اشتراكك',
    };

/// The phone's top line: the logo or the page's name, and the viewer, who opens the settings.
class _PhoneTop extends StatelessWidget {
  const _PhoneTop({required this.at, required this.onSettings});
  final Section at;
  final VoidCallback onSettings;
  @override
  Widget build(BuildContext context) {
    final top = topOf(context) + 6, side = padOf(context);
    final live = at == Section.live;
    return SizedBox(
      height: top + 54,
      child: Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                  color: live ? C.bg : null,
                  gradient: live
                      ? null
                      : const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, .45, 1],
                          colors: [Color(0xE60A0A0C), Color(0x990A0A0C), C.clear])),
            ),
          ),
        ),
        if (at == Section.home)
          PositionedDirectional(top: top + 5, start: side, child: const IgnorePointer(child: Logo(width: 38)))
        else if (live)
          PositionedDirectional(
              top: top + 1,
              start: side,
              child: Text(at.label, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700))),
        PositionedDirectional(
          top: top,
          end: side,
          child: Semantics(
            button: true,
            label: 'ملفك والإعدادات',
            child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onSettings,
                child: Avatar(AppScope.of(context).avatar, size: 44, ring: const Color(0x40FFFFFF))),
          ),
        ),
      ]),
    );
  }
}

/// The phone's tabs float over the page like a pane of dark glass, with search beside them.
class _PhoneTabs extends StatelessWidget {
  const _PhoneTabs({required this.at, required this.onGo});
  final Section at;
  final void Function(Section) onGo;

  static const _height = 64.0;

  Widget _glass({required Widget child, double? width}) => ClipRRect(
        borderRadius: BorderRadius.circular(_height / 2),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: width,
            height: _height,
            decoration: BoxDecoration(
                color: const Color(0xA61A1A1E),
                borderRadius: BorderRadius.circular(_height / 2),
                border: Border.all(color: const Color(0x2EFFFFFF))),
            child: child,
          ),
        ),
      );

  Widget _tab(BuildContext context, Section x) {
    final on = x == at;
    final color = on ? const Color(0xFFFF5A63) : C.text;
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onGo(x),
          child: AnimatedContainer(
            duration: motion(context, 180),
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(
                color: on ? const Color(0x33FFFFFF) : const Color(0x00FFFFFF), borderRadius: BorderRadius.circular(28)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(x.icon, size: 23, color: color),
              const SizedBox(height: 2),
              Text(x.label,
                  maxLines: 1,
                  style: TextStyle(fontSize: 10.5, height: 1.4, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: color)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, barOf(context)),
        child: Row(children: [
          Expanded(
              child: _glass(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Row(children: [for (final x in Section.tabs) _tab(context, x)])))),
          const SizedBox(width: 9),
          _glass(
            width: _height,
            child: IconButton(
                tooltip: 'بحث',
                onPressed: () => unawaited(openSearch(context)),
                icon: const Icon(Icons.search_rounded, size: 27)),
          ),
        ]),
      );
}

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
          padding: EdgeInsets.fromLTRB(padOf(context), 16, padOf(context), 16),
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
                  RoundButton(Icons.search_rounded, 'بحث (Ctrl+F)', () => unawaited(openSearch(context)),
                      color: at == Section.home ? C.glass : const Color(0xFF232327)),
                  const SizedBox(width: 12),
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
                  // A narrow window has no room for it; the settings lead to the same place.
                  if (labels) ...[
                    const SizedBox(width: 12),
                    Lift(
                      radius: 24,
                      scale: 1.08,
                      child: Tooltip(
                        message: 'ملفك',
                        child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => onGo(Section.settings),
                            child: Avatar(AppScope.of(context).avatar, ring: const Color(0x40FFFFFF))),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ]),
        );
      });
}
