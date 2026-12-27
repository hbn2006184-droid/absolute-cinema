import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The mark: an A whose left leg is a strip of film.
class LogoPainter extends CustomPainter {
  const LogoPainter(
      {this.strip = C.red, this.leg = C.text, this.hole = C.bg, this.stripShown = 1, this.legShown = 1, this.run});
  final Color strip, leg, hole;

  /// How much of each leg is drawn: the strip grows upwards, the other leg downwards.
  final double stripShown, legShown;

  /// Place of the light running up the holes, 0 to 1, or null when it rests.
  final double? run;

  static const ratio = 344 / 386;
  static final _leg = Path()
    ..addPolygon(const [
      Offset(312, 84), Offset(452, 428), Offset(356, 428), Offset(325, 350),
      Offset(196, 350), Offset(218, 300), Offset(306, 300), Offset(264, 194),
    ], true);
  static final _strip = Path()
    ..addPolygon(const [Offset(216, 84), Offset(312, 84), Offset(162, 428), Offset(66, 428)], true);
  static final _hole = RRect.fromRectAndRadius(const Rect.fromLTWH(-17, -13, 34, 26), const Radius.circular(6));

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 386, size.height / 344)
      ..translate(-66, -84);
    if (legShown > 0) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(60, 80, 460, 84 + 344 * legShown + (legShown == 1 ? 4 : 0)))
        ..drawPath(_leg, Paint()..color = leg)
        ..restore();
    }
    if (stripShown > 0) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(60, 428 - 344 * stripShown - (stripShown == 1 ? 4 : 0), 460, 432))
        ..drawPath(_strip, Paint()..color = strip);
      for (var i = 0; i < 5; i++) {
        // The bottom hole lights first.
        final since = run == null ? 1.0 : (run! - (4 - i) * .117) % 1.0;
        final lit = run == null ? 0.0 : (since < .15 ? 1.0 : max(0.0, 1 - (since - .15) / .28));
        canvas
          ..save()
          ..translate(243 - 27.0 * i, 132 + 62.0 * i)
          ..rotate(23.6 * pi / 180)
          ..drawRRect(_hole, Paint()..color = Color.lerp(hole, Colors.white, lit)!)
          ..restore();
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.run != run || old.stripShown != stripShown || old.legShown != legShown || old.strip != strip || old.hole != hole;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.width = 42, this.faint = false, this.on = C.bg});
  final double width;

  /// Quiet greys, for places where a picture is missing.
  final bool faint;

  /// What the mark stands on, seen through the holes.
  final Color on;
  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(width, width * LogoPainter.ratio),
        painter: faint
            ? LogoPainter(strip: const Color(0xFF4A1218), leg: const Color(0xFF3A3A40), hole: on)
            : LogoPainter(hole: on),
      );
}

/// The loading sign: light running up the film strip.
class Loading extends StatefulWidget {
  const Loading({super.key, this.width = 64});
  final double width;
  @override
  State<Loading> createState() => _LoadingState();
}

class _LoadingState extends State<Loading> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _run.stop() : unawaited(_run.repeat());
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'جاري التحميل',
        child: AnimatedBuilder(
          animation: _run,
          builder: (_, __) => CustomPaint(
              size: Size(widget.width, widget.width * LogoPainter.ratio), painter: LogoPainter(run: _run.value)),
        ),
      );
}

/// Opens the app: the strip rises, the other leg falls, the name appears, and the light runs until [ready].
class Intro extends StatefulWidget {
  const Intro({super.key, required this.ready, required this.play, required this.child});
  final bool ready, play;
  final Widget child;

  static const length = Duration(milliseconds: 2100);
  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with TickerProviderStateMixin {
  late final _draw = AnimationController(vsync: this, duration: Intro.length);
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  bool _started = false, _drawn = false, _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.play || MediaQuery.disableAnimationsOf(context)) {
      _drawn = true;
      _draw.value = 1;
      return;
    }
    unawaited(_run.repeat());
    unawaited(_draw.forward().whenComplete(() {
      if (mounted) setState(() => _drawn = true);
    }));
  }

  @override
  void dispose() {
    _draw.dispose();
    _run.dispose();
    super.dispose();
  }

  double _part(double from, double to) =>
      Curves.easeOutCubic.transform(((_draw.value - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final done = widget.ready && _drawn;
    return Stack(textDirection: TextDirection.rtl, fit: StackFit.expand, children: [
      if (widget.ready) widget.child,
      if (!_gone)
        IgnorePointer(
          ignoring: done,
          child: AnimatedOpacity(
            opacity: done ? 0 : 1,
            duration: Duration(milliseconds: widget.play ? 350 : 1),
            onEnd: () {
              if (mounted && done) {
                _run.stop();
                setState(() => _gone = true);
              }
            },
            child: ColoredBox(
              color: C.bg,
              child: AnimatedBuilder(
                animation: Listenable.merge([_draw, _run]),
                builder: (_, __) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  CustomPaint(
                    size: const Size(260, 260 * LogoPainter.ratio),
                    painter: LogoPainter(
                        stripShown: _part(0, .34),
                        legShown: _part(.32, .66),
                        run: _run.isAnimating ? _run.value : null),
                  ),
                  const SizedBox(height: 34),
                  Opacity(
                    opacity: _part(.62, .88),
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - _part(.62, .88))),
                      child: const Text(appName,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                              fontFamily: 'Alexandria',
                              fontSize: 38,
                              fontWeight: FontWeight.w700,
                              color: C.text,
                              decoration: TextDecoration.none)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
