import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/street.dart';
import 'first_run.dart' show Avatar;
import 'ticket.dart' show paper;
import 'widgets.dart';

/// The light of one cinema: what comes through its doors, and its sign.
class Glow {
  const Glow(this.deep, this.soft);
  final Color deep, soft;
  static const all = [
    Glow(Color(0xFFE0813A), Color(0xFFFFB470)),
    Glow(Color(0xFF2FA396), Color(0xFF7FE3D6)),
    Glow(Color(0xFF8A5BD6), Color(0xFFC9A8FF)),
    Glow(Color(0xFFD94F86), Color(0xFFFFA3C6)),
    Glow(Color(0xFF3F7FDB), Color(0xFF9CC4FF)),
    Glow(Color(0xFF6BA53C), Color(0xFFC0E68C)),
  ];

  static Glow of(String id) => all[Looks.of(id).$1];
}

/// Which light and which shape each cinema has. Neighbours never look alike while there are enough of both.
abstract final class Looks {
  static final _given = <String, (int, int)>{};

  static (int, int) of(String id) => _given[id] ??= () {
        int free(int from, int all, Iterable<int> taken) {
          for (var i = 0; i < all; i++) {
            if (!taken.contains((from + i) % all)) return (from + i) % all;
          }
          return from % all;
        }

        final n = _given.length, sum = _sum(id);
        final last = _given.values.skip(max(0, n - Glow.all.length + 1));
        return (
          free(sum, Glow.all.length, last.map((g) => g.$1)),
          free(sum ~/ 6, FrontShape.values.length, last.skip(max(0, last.length - FrontShape.values.length + 1)).map((g) => g.$2)),
        );
      }();
}

int _sum(String id) => id.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);

enum FrontShape {
  deco, arch, tower, slab, gable;

  static FrontShape of(String id) => values[Looks.of(id).$2];

  Path outline(Rect r) {
    Path line(List<(double, double)> l) => Path()
      ..addPolygon([for (final (x, y) in l) Offset(r.left + x * r.width, r.bottom - y * r.height)], true);
    return switch (this) {
      deco => line(const [(0, 0), (0, .72), (.1, .72), (.1, .82), (.22, .82), (.22, .92), (.36, .92), (.36, 1), (.64, 1), (.64, .92), //
          (.78, .92), (.78, .82), (.9, .82), (.9, .72), (1, .72), (1, 0)]),
      slab => line(const [(0, 0), (0, .88), (.06, .88), (.06, .95), (.16, .95), (.16, 1), (.84, 1), (.84, .95), (.94, .95), (.94, .88), (1, .88), (1, 0)]),
      tower => line(const [(0, 0), (0, .8), (.08, .8), (.08, .86), (.3, .86), (.3, .96), (.36, 1), (.64, 1), (.7, .96), (.7, .86), (.92, .86), (.92, .8), (1, .8), (1, 0)]),
      gable => line(const [(0, 0), (0, .74), (.14, .74), (.5, 1), (.86, .74), (1, .74), (1, 0)]),
      arch => Path()
        ..moveTo(r.left, r.bottom)
        ..lineTo(r.left, r.bottom - r.height * .66)
        ..lineTo(r.left + r.width * .1, r.bottom - r.height * .66)
        ..arcToPoint(Offset(r.left + r.width * .9, r.bottom - r.height * .66), radius: Radius.elliptical(r.width * .4, r.height * .34))
        ..lineTo(r.right, r.bottom - r.height * .66)
        ..lineTo(r.right, r.bottom)
        ..close(),
    };
  }
}

/// Where the parts of a front stand, in a box [width] wide with the pavement at [ground].
class _Plan {
  _Plan(this.width, this.ground, this.height)
      : body = Rect.fromLTWH(width * .048, ground - height, width * .904, height),
        sign = (height * .17).clamp(48.0, 150.0);
  final double width, ground, height, sign;
  final Rect body;
  double get door => height * .3;
  Rect get canopy => Rect.fromLTWH(0, ground - door - sign, width, sign);
  Rect get words => canopy.deflate((sign * .17).clamp(12.0, 17.0));
  Rect get entrance => Rect.fromLTRB(body.left + body.width * .07, ground - door, body.right - body.width * .07, ground);
  Rect get doors => Rect.fromCenter(center: entrance.center, width: entrance.width * .5, height: door);
  Rect poster(bool left) {
    final w = entrance.width * .195, h = min(door * .7, w * 1.5);
    return Rect.fromLTWH(left ? entrance.left + entrance.width * .027 : entrance.right - entrance.width * .027 - w, entrance.top + door * .17, w, h);
  }
}

class _FrontPainter extends CustomPainter {
  _FrontPainter({required this.height, required this.ground, required this.shape, required this.glow, required this.lit, required this.open});
  final double height, ground;
  final FrontShape shape;
  final Glow glow;
  final bool lit, open;
  static const _lamp = Color(0xFFFFF1C9), _gold = Color(0xFFFFD98A);

  /// Lamps around a box, each a point with a round end, so a whole row is one stroke of the pen.
  void _bulbs(Canvas c, Rect r) {
    final n = max(4, (2 * (r.width + r.height) / 17).round()), step = 2 * (r.width + r.height) / n;
    final at = <Offset>[];
    for (var i = 0; i < n; i++) {
      var d = i * step;
      if (d < r.width) {
        at.add(Offset(r.left + d, r.top));
      } else if ((d -= r.width) < r.height) {
        at.add(Offset(r.right, r.top + d));
      } else if ((d -= r.height) < r.width) {
        at.add(Offset(r.right - d, r.bottom));
      } else {
        at.add(Offset(r.left, r.bottom - (d - r.width)));
      }
    }
    _points(c, at, 5.4);
  }

  void _points(Canvas c, List<Offset> at, double size) {
    final p = Paint()..strokeCap = StrokeCap.round;
    if (lit) c.drawPoints(ui.PointMode.points, at, p..color = _gold.withValues(alpha: .16)..strokeWidth = size * 2.3);
    c.drawPoints(ui.PointMode.points, at, p..color = lit ? _lamp : const Color(0xFF3A3A40)..strokeWidth = size);
  }

  void _front(Canvas c, _Plan p) {
    final path = shape.outline(p.body), edge = Paint()..color = lit ? const Color(0xFF2F2F37) : const Color(0xFF1F1F25);
    c.drawPath(path, Paint()..color = lit ? const Color(0xFF1D1D23) : const Color(0xFF141418));
    c.save();
    c.clipPath(path);
    final n = max(5, p.body.width ~/ 26);
    for (var k = 1; k < n; k++) {
      c.drawRect(Rect.fromLTWH(p.body.left + p.body.width * k / n, p.body.top, 2, height), edge);
    }
    for (final f in const [.72, .6]) {
      c.drawRect(Rect.fromLTWH(p.body.left, ground - height * f, p.body.width, 4), edge);
    }
    if (lit) {
      c.drawRect(
          p.body,
          Paint()
            ..shader = ui.Gradient.linear(p.body.bottomCenter, p.body.topCenter,
                [glow.deep.withValues(alpha: .55), glow.deep.withValues(alpha: .16), glow.deep.withValues(alpha: .05)], const [0, .55, 1]));
    }
    c.restore();
    c.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lit ? 2 : 1.5
          ..color = lit ? glow.soft.withValues(alpha: .55) : const Color(0xFF2A2A31));

    final e = p.entrance, d = p.doors, ink = Paint()..color = const Color(0xFF0C0C0F);
    c.drawRect(e, ink);
    if (lit) {
      c.drawRect(d, Paint()..shader = ui.Gradient.linear(d.topCenter, d.bottomCenter, [glow.soft, glow.deep]));
      if (open) {
        final shade = Paint()..color = const Color(0xB80C0C0F), w = d.width * .17, h = d.height * .06;
        c
          ..drawRect(d, Paint()..shader = ui.Gradient.radial(d.center, d.height * .6, [const Color(0xFFFFF6DF), glow.soft.withValues(alpha: .6), glow.deep.withValues(alpha: 0)], const [0, .5, 1]))
          ..drawPath(Path()..addPolygon([d.topLeft, d.bottomLeft, d.bottomLeft.translate(w, 0), d.topLeft.translate(w, h)], true), shade)
          ..drawPath(Path()..addPolygon([d.topRight, d.bottomRight, d.bottomRight.translate(-w, 0), d.topRight.translate(-w, h)], true), shade);
      } else {
        final line = Paint()..color = const Color(0x990C0C0F);
        for (var k = 1; k < 4; k++) {
          c.drawRect(Rect.fromLTWH(d.left + d.width * k / 4 - 2, d.top, 4, d.height), line);
        }
        c.drawRect(Rect.fromLTWH(d.left, d.top + d.height * .2, d.width, 3), line);
        for (final k in const [1, 3]) {
          for (final s in const [-8.0, 5.0]) {
            c.drawRect(Rect.fromLTWH(d.left + d.width * k / 4 + s, d.top + d.height * .5, 3, d.height * .2), ink);
          }
        }
      }
      for (final left in const [true, false]) {
        final f = p.poster(left);
        c
          ..drawRect(f.inflate(4), Paint()..color = const Color(0xFF3A3A42))
          ..drawRect(Rect.fromLTWH(f.left + f.width * .2, f.top - 11, f.width * .6, 4), Paint()..color = _lamp);
      }
    } else {
      c.drawRect(d, Paint()..color = const Color(0xFF17171B));
      for (var y = d.top + 9; y < d.bottom; y += 9) {
        c.drawRect(Rect.fromLTWH(d.left, y, d.width, 2), Paint()..color = const Color(0xFF0E0E11));
      }
      for (final left in const [true, false]) {
        c
          ..drawRect(p.poster(left).inflate(2), Paint()..color = const Color(0xFF232328))
          ..drawRect(p.poster(left), Paint()..color = const Color(0xFF121215));
      }
    }

    final m = p.canopy;
    c.drawPath(
        Path()..addPolygon([m.bottomLeft, m.bottomRight, m.bottomRight.translate(-m.width * .07, 15), m.bottomLeft.translate(m.width * .07, 15)], true),
        Paint()..color = lit ? const Color(0xFF5F0A11) : const Color(0xFF101013));
    if (lit) {
      final k = (m.width * .84 / 16).floor();
      _points(c, [for (var i = 0; i <= k; i++) Offset(m.left + m.width * .08 + m.width * .84 * i / k, m.bottom + 7)], 4.6);
    }
    c.drawRRect(RRect.fromRectAndRadius(m, const Radius.circular(5)), Paint()..color = lit ? C.red : const Color(0xFF1B1B20));
    _bulbs(c, m.deflate((p.sign * .17).clamp(12.0, 17.0) / 2));
    c.drawRect(p.words, Paint()..color = lit ? paper : const Color(0xFF232329));
  }

  @override
  void paint(Canvas c, Size s) {
    final p = _Plan(s.width, ground, height);
    final road = Rect.fromLTRB(0, ground, s.width, s.height);
    if (lit && !open) {
      // Two lamps on the roof sweep the sky.
      for (final (x, lean) in [(p.body.center.dx - p.body.width * .2, -.3), (p.body.center.dx + p.body.width * .2, .24)]) {
        final from = Offset(x, p.body.top + height * .12);
        c
          ..save()
          ..translate(from.dx, from.dy)
          ..rotate(lean)
          ..drawPath(
              Path()..addPolygon([const Offset(-5, 0), Offset(-height * .09, -height), Offset(height * .09, -height), const Offset(5, 0)], true),
              Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, -height), [glow.soft.withValues(alpha: .24), glow.soft.withValues(alpha: 0)]))
          ..restore();
      }
    }
    _front(c, p);
    // The wet road shows it all once more, fainter with every step.
    c
      ..save()
      ..clipRect(road)
      ..drawRect(road, Paint()..color = const Color(0xFF0E0E12))
      ..save()
      ..translate(0, ground * 2)
      ..scale(1, -1);
    if (lit) _front(c, p);
    c
      ..restore()
      ..drawRect(road, Paint()..shader = ui.Gradient.linear(road.topCenter, road.bottomCenter, const [Color(0xC80E0E12), Color(0xFF0E0E12)]))
      ..restore();
    if (lit) {
      final deep = s.height - ground;
      c.drawPath(
          Path()
            ..addPolygon([
              p.doors.bottomLeft, p.doors.bottomRight, //
              Offset(s.width * 1.08, ground + deep), Offset(-s.width * .08, ground + deep),
            ], true),
          Paint()..shader = ui.Gradient.linear(Offset(0, ground), Offset(0, ground + deep), [glow.deep.withValues(alpha: .6), glow.deep.withValues(alpha: 0)]));
    }
  }

  @override
  bool shouldRepaint(_FrontPainter o) =>
      o.height != height || o.ground != ground || o.shape != shape || o.glow != glow || o.lit != lit || o.open != open;
}

/// One cinema of the street, with its sign, its words and who is inside.
class CinemaFront extends StatelessWidget {
  const CinemaFront(
      {super.key, required this.width, required this.ground, required this.height, required this.of, this.lit = false, this.open = false, this.words = '',
      this.small = '', this.poster = '', this.inside = const []});
  final double width, ground, height;
  final Viewer of;
  final bool lit, open;

  /// What the lit board says, and a line under it.
  final String words, small;
  final String poster;
  final List<Viewer> inside;

  @override
  Widget build(BuildContext context) {
    final p = _Plan(width, ground, height), glow = Glow.of(of.id), shape = FrontShape.of(of.id);
    final face = (p.doors.width * .42).clamp(34.0, 92.0);
    final shown = inside.take(3).toList();
    final named = shape == FrontShape.gable ? .55 : .74;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
          child: RepaintBoundary(
              child: CustomPaint(painter: _FrontPainter(height: height, ground: ground, shape: shape, glow: glow, lit: lit, open: open)))),
      Positioned(
        left: p.body.left + p.body.width * .1,
        width: p.body.width * .8,
        // Between the roof and the board.
        top: p.canopy.top - (p.canopy.top - p.body.top) * named,
        height: (p.canopy.top - p.body.top) * (named - .08),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('سينما ${of.name}',
                style: TextStyle(
                    fontSize: (width * .108).clamp(18.0, 60.0),
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                    color: lit ? glow.soft : const Color(0xFF8F8B95),
                    shadows: lit ? [Shadow(color: glow.deep, blurRadius: 16)] : null)),
          ),
        ),
      ),
      Positioned.fromRect(
        rect: p.words,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(words,
                    style: TextStyle(
                        fontSize: lit ? (p.sign * .36).clamp(17.0, 52.0) : 14,
                        height: 1.3,
                        fontWeight: lit ? FontWeight.w800 : FontWeight.w600,
                        color: lit ? C.bg : C.muted)),
              ),
            ),
            if (small.isNotEmpty)
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(small,
                      style: TextStyle(
                          fontSize: (p.sign * .16).clamp(12.0, 21.0), height: 1.35, fontWeight: FontWeight.w600, color: const Color(0xFF6B1018))),
                ),
              ),
          ]),
        ),
      ),
      if (lit)
        for (final left in const [true, false]) Positioned.fromRect(rect: p.poster(left), child: Art(poster, cacheWidth: 240)),
      if (lit && shown.isNotEmpty)
        Positioned(
          left: p.entrance.left,
          width: p.entrance.width,
          top: p.doors.center.dy - face / 2,
          height: face,
          child: Center(
            child: SizedBox(
              width: face + (shown.length - 1) * face * .78,
              child: Stack(children: [
                for (final (i, v) in shown.indexed)
                  PositionedDirectional(start: i * face * .78, child: Avatar(v.avatar, size: face, ring: C.text)),
              ]),
            ),
          ),
        ),
    ]);
  }
}

/// The dark town behind the street, and its stars.
class NightSky extends StatelessWidget {
  const NightSky({super.key, required this.ground});
  final double ground;
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _Sky(ground)));
}

class _Sky extends CustomPainter {
  _Sky(this.ground);
  final double ground;
  @override
  void paint(Canvas c, Size s) {
    final r = Random(3), town = Path()..moveTo(0, ground);
    for (var x = 0.0; x < s.width;) {
      final w = 46 + r.nextInt(64), h = ground * (.24 + r.nextDouble() * .24);
      town.lineTo(x, ground - h);
      x += w;
      town.lineTo(x, ground - h);
    }
    c.drawPath(town..lineTo(s.width, ground), Paint()..color = const Color(0xFF101014));
    for (var i = 0; i < s.width / 26; i++) {
      c.drawCircle(Offset(r.nextDouble() * s.width, r.nextDouble() * ground * .5), .8 + r.nextDouble() * .6,
          Paint()..color = C.text.withValues(alpha: .25 + r.nextDouble() * .45));
    }
    c.drawRect(Rect.fromLTRB(0, ground, s.width, s.height), Paint()..color = const Color(0xFF0E0E12));
  }

  @override
  bool shouldRepaint(_Sky o) => o.ground != ground;
}
