import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme.dart';

Duration motion(BuildContext context, [int ms = 170]) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// Small pop for buttons: grows under the mouse with a red glow, sinks while pressed.
class Lift extends StatefulWidget {
  const Lift({super.key, required this.child, this.radius = 10, this.scale = 1.05, this.enabled = true});
  final Widget child;
  final double radius, scale;
  final bool enabled;
  @override
  State<Lift> createState() => _LiftState();
}

class _LiftState extends State<Lift> {
  bool _on = false, _down = false;

  @override
  Widget build(BuildContext context) {
    final on = _on && widget.enabled;
    final down = _down && widget.enabled;
    return MouseRegion(
      opaque: false,
      onEnter: (_) => setState(() => _on = true),
      onExit: (_) => setState(() => _on = _down = false),
      child: Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: down ? .97 : (on ? widget.scale : 1),
          duration: motion(context, 130),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: motion(context, 130),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              boxShadow: [
                BoxShadow(color: C.red.withValues(alpha: on ? .5 : 0), blurRadius: on ? 20 : 0, offset: const Offset(0, 3)),
              ],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A card that pops out under the mouse with light behind it in the colours of its own picture.
class Pop extends StatefulWidget {
  const Pop(
      {super.key,
      required this.label,
      required this.onTap,
      required this.child,
      this.glow,
      this.radius = 10,
      this.scale = 1.08,
      this.over,
      this.onMenu});
  final String label;
  final VoidCallback? onTap;
  final Widget child;

  /// The same picture again; it is blurred to make the light. Without one the light is red.
  final Widget? glow;
  final double radius, scale;

  /// Shown on top while the mouse is on the card.
  final Widget? over;

  /// Right click or long press, with the place on the screen.
  final void Function(Offset at)? onMenu;
  @override
  State<Pop> createState() => _PopState();
}

/// Dark posters would give no light on a black page, so their colours are turned up.
const _brighter = ColorFilter.matrix([
  1.7, 0, 0, 0, 28, //
  0, 1.7, 0, 0, 28,
  0, 0, 1.7, 0, 28,
  0, 0, 0, 1, 0,
]);

class _PopState extends State<Pop> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final on = _hover || _focus;
    final shape = BorderRadius.circular(widget.radius);
    final menu = widget.onMenu;
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onSecondaryTapDown: menu == null ? null : (d) => menu(d.globalPosition),
          onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
          child: AnimatedScale(
            scale: on ? widget.scale : 1,
            duration: motion(context, 190),
            curve: Curves.easeOutCubic,
            child: Stack(clipBehavior: Clip.none, fit: StackFit.passthrough, children: [
              if (on)
                Positioned(
                  left: -3,
                  right: -3,
                  top: 2,
                  bottom: -9,
                  child: IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: motion(context, 220),
                      builder: (_, v, child) => Opacity(opacity: v, child: child),
                      child: widget.glow == null
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                  borderRadius: shape, boxShadow: const [BoxShadow(color: C.red, blurRadius: 22)]))
                          : ImageFiltered(
                              imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18, tileMode: TileMode.decal),
                              child: ColorFiltered(
                                  colorFilter: _brighter, child: ClipRRect(borderRadius: shape, child: widget.glow))),
                    ),
                  ),
                ),
              ClipRRect(
                borderRadius: shape,
                child: Stack(fit: StackFit.passthrough, children: [
                  widget.child,
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: widget.onTap,
                        onFocusChange: (v) => setState(() => _focus = v),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: shape,
                            border: Border.all(color: _focus ? C.bright : Colors.transparent, width: 3),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_hover && widget.over != null) Positioned.fill(child: Center(child: widget.over)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
