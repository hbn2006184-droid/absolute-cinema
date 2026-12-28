import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../core/theme.dart';
import 'motion.dart';
import 'phone.dart';
import 'search_page.dart';
import 'shell.dart';

/// Keeps the phone's tabs over a page. They draw in while the viewer scrolls down, and open again on the way up.
class PhoneFrame extends StatefulWidget {
  const PhoneFrame({super.key, required this.child});
  final Widget child;
  @override
  State<PhoneFrame> createState() => _PhoneFrameState();
}

class _PhoneFrameState extends State<PhoneFrame> {
  bool _small = false;

  bool _scrolled(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.direction == ScrollDirection.idle) return false;
    final small = n.direction == ScrollDirection.reverse && n.metrics.pixels > 40;
    if (small != _small) setState(() => _small = small);
    return false;
  }

  @override
  Widget build(BuildContext context) => !Phone.of(context)
      ? widget.child
      : Stack(children: [
          NotificationListener<UserScrollNotification>(onNotification: _scrolled, child: widget.child),
          Positioned(
              bottom: 0, left: 0, right: 0, child: PhoneTabs(small: _small, onOpen: () => setState(() => _small = false))),
        ]);
}

/// The phone's tabs float over the page like a pane of dark glass, with search beside them.
class PhoneTabs extends StatelessWidget {
  const PhoneTabs({super.key, this.small = false, required this.onOpen});
  final bool small;
  final VoidCallback onOpen;

  static const _height = 64.0;

  Widget _glass({required Widget child}) => ClipRRect(
        borderRadius: BorderRadius.circular(_height / 2),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: const Color(0xA61A1A1E),
                borderRadius: BorderRadius.circular(_height / 2),
                border: Border.all(color: const Color(0x2EFFFFFF))),
            child: child,
          ),
        ),
      );

  void _go(BuildContext context, Section x) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    Shell.now.value = x;
  }

  Widget _tab(BuildContext context, Section x, {required bool on}) {
    final color = on ? const Color(0xFFFF5A63) : C.text;
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _go(context, x),
          child: AnimatedContainer(
            duration: motion(context, 180),
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            decoration: BoxDecoration(
                color: on ? const Color(0x33FFFFFF) : const Color(0x00FFFFFF), borderRadius: BorderRadius.circular(28)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(x.icon, size: 23, color: color),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(x.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                        fontSize: 10.5, height: 1.4, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: color)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, barOf(context)),
        child: LayoutBuilder(
          builder: (context, box) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _glass(
              child: ValueListenableBuilder<Section>(
                valueListenable: Shell.now,
                builder: (context, at, _) {
                  final full = box.maxWidth - _height - 9;
                  return AnimatedContainer(
                    duration: motion(context, 240),
                    curve: Curves.easeOutCubic,
                    width: small ? _height : full,
                    height: _height,
                    child: small
                        ? IconButton(
                            tooltip: 'القائمة',
                            onPressed: onOpen,
                            icon: Icon(at.icon, size: 26, color: const Color(0xFFFF5A63)))
                        : OverflowBox(
                            // Laid out at full width from the start, so nothing jumps while it opens.
                            minWidth: full,
                            maxWidth: full,
                            alignment: AlignmentDirectional.centerStart,
                            child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: Row(children: [for (final x in Section.tabs) _tab(context, x, on: x == at)])),
                          ),
                  );
                },
              ),
            ),
            _glass(
              child: SizedBox.square(
                dimension: _height,
                child: IconButton(
                    tooltip: 'بحث',
                    onPressed: () => unawaited(openSearch(context)),
                    icon: const Icon(Icons.search_rounded, size: 27)),
              ),
            ),
          ]),
        ),
      );
}
