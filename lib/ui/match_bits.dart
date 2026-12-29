import 'dart:math';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/matches_client.dart';
import '../state/matches.dart';
import 'ticket.dart';
import 'widgets.dart';

const _grey = 0xFF6A6A70;
Color colorOf(Team t) => Color(t.color ?? _grey);

/// The club's own crest, or a plain shield in its colour.
class Crest extends StatelessWidget {
  const Crest(this.team, {super.key, required this.size});
  final Team team;
  final double size;
  @override
  Widget build(BuildContext context) {
    final shield = CustomPaint(size: Size.square(size), painter: _Shield(colorOf(team)));
    if (team.picture.isEmpty) return ExcludeSemantics(child: shield);
    if (Art.testPicture != null) return shield;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Image.network(team.picture,
            fit: BoxFit.contain,
            cacheWidth: 300,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => shield,
            frameBuilder: (_, child, frame, now) => frame != null || now ? child : const SizedBox.expand()),
      ),
    );
  }
}

class _Shield extends CustomPainter {
  const _Shield(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    Offset at(double x, double y) => Offset(s.width * x, s.height * y);
    final p = Path()
      ..moveTo(at(.5, .06).dx, at(.5, .06).dy)
      ..lineTo(at(.86, .19).dx, at(.86, .19).dy)
      ..lineTo(at(.86, .5).dx, at(.86, .5).dy)
      ..cubicTo(at(.86, .74).dx, at(.86, .74).dy, at(.7, .88).dx, at(.7, .88).dy, at(.5, .95).dx, at(.5, .95).dy)
      ..cubicTo(at(.3, .88).dx, at(.3, .88).dy, at(.14, .74).dx, at(.14, .74).dy, at(.14, .5).dx, at(.14, .5).dy)
      ..lineTo(at(.14, .19).dx, at(.14, .19).dy)
      ..close();
    c
      ..drawPath(p, Paint()..color = color)
      ..save()
      ..clipPath(p)
      ..drawRect(Rect.fromLTRB(s.width * .5, 0, s.width, s.height), Paint()..color = const Color(0x40000000))
      ..restore()
      ..drawPath(p, Paint()
        ..color = const Color(0x59FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, s.width * .025));
  }

  @override
  bool shouldRepaint(_Shield old) => old.color != color;
}

/// Twelve hours, with ص in the morning and م from noon on.
String clockOf(DateTime d) => '${(d.hour + 11) % 12 + 1}:${'${d.minute}'.padLeft(2, '0')} ${d.hour < 12 ? 'ص' : 'م'}';

/// The same with a small letter, so that the time itself stays the biggest.
class ClockText extends StatelessWidget {
  const ClockText(this.at, {super.key, required this.style});
  final DateTime at;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    final parts = clockOf(at).split(' ');
    return Text.rich(
        TextSpan(text: parts[0], children: [TextSpan(text: ' ${parts[1]}', style: TextStyle(fontSize: (style.fontSize ?? 16) * .55))]),
        style: style, maxLines: 1, softWrap: false);
  }
}

/// Where a match stands, in words.
String standing(Game g, DateTime now) {
  switch (g.at(now)) {
    case Stage.half:
      return 'استراحة';
    case Stage.done:
      return 'انتهت';
    case Stage.off:
      return 'مؤجلة';
    case Stage.soon:
      return untilStart(g, now);
    case Stage.live:
      if (g.sport == Sport.basketball && (g.period ?? 0) > 0) {
        final q = g.period! > 4 ? 'وقت إضافي' : 'الربع ${g.period}';
        return g.minute == null ? q : '$q، ${g.minute}';
      }
      final m = g.minute;
      return m == null || m.isEmpty || !RegExp(r'^\d').hasMatch(m) ? 'مباشر' : 'الدقيقة $m';
  }
}

String untilStart(Game g, DateTime now) {
  final m = (g.start.difference(now).inSeconds / 60).ceil();
  return switch (m) {
    <= 0 => 'تبدأ الآن',
    1 => 'بعد دقيقة',
    2 => 'بعد دقيقتين',
    <= 10 => 'بعد $m دقائق',
    < 60 => 'بعد $m دقيقة',
    < 120 => 'بعد ساعة',
    < 180 => 'بعد ساعتين',
    < 660 => 'بعد ${m ~/ 60} ساعات',
    < 1440 => 'بعد ${m ~/ 60} ساعة',
    _ => clockOf(g.start),
  };
}

const _weekdays = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
String dayName(DateTime d, DateTime now) => switch (Matches.dayOf(d).difference(Matches.dayOf(now)).inHours / 24) {
      > -.5 && < .5 => 'اليوم',
      > .5 && < 1.5 => 'غدًا',
      > -1.5 && < -.5 => 'أمس',
      _ => _weekdays[d.weekday - 1],
    };

/// Two numbers with a short line between them; the first team's stands on the right, like its name.
class Score extends StatelessWidget {
  const Score(this.game, {super.key, required this.size, this.color = C.text, this.second, this.dash, this.hidden = false});
  final Game game;
  final double size;
  final Color color;
  final Color? second, dash;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    final h = hidden ? '؟' : '${game.hs}', a = hidden ? '؟' : '${game.as}';
    // Basketball has three figures on each side.
    final s = max(h.length, a.length) > 2 ? size * .56 : max(h.length, a.length) > 1 ? size * .8 : size;
    TextStyle t(Color c) => TextStyle(fontSize: s, height: 1.12, fontWeight: FontWeight.w800, color: c);
    return Semantics(
      label: hidden ? 'النتيجة مخفية' : '${game.home.name} $h، ${game.away.name} $a',
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(h, style: t(color)),
          Container(width: s * .2, height: max(2, s * .06), color: dash ?? second ?? color, margin: EdgeInsets.symmetric(horizontal: s * .15)),
          Text(a, style: t(second ?? color)),
        ]),
      ),
    );
  }
}

/// Bites taken out of a ticket's edge, on both ends of the line it is torn along.
class Bites extends CustomClipper<Path> {
  const Bites({this.left, this.top, required this.notch, this.radius = 14, this.rough = false});

  /// How far the line stands from the left, or from the top.
  final double? left, top;
  final double notch, radius;

  /// The left edge was torn off.
  final bool rough;
  @override
  Path getClip(Size s) {
    final Path body;
    if (rough) {
      body = Path()..moveTo(s.width - radius, 0)..quadraticBezierTo(s.width, 0, s.width, radius)..lineTo(s.width, s.height - radius)
        ..quadraticBezierTo(s.width, s.height, s.width - radius, s.height);
      final n = max(4, (s.height / 8).round());
      for (var i = n; i >= 0; i--) {
        body.lineTo(i.isOdd ? 6 : 0, s.height * i / n);
      }
      body.close();
      return body;
    }
    body = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(radius)));
    final cuts = Path();
    for (final p in left != null ? [Offset(left!, 0), Offset(left!, s.height)] : [Offset(0, top!), Offset(s.width, top!)]) {
      cuts.addOval(Rect.fromCircle(center: p, radius: notch));
    }
    return Path.combine(PathOperation.difference, body, cuts);
  }

  @override
  bool shouldReclip(Bites old) => old.left != left || old.top != top || old.rough != rough;
}

/// A dashed line, across or down.
class Dashes extends StatelessWidget {
  const Dashes({super.key, this.color = C.bg, this.down = false, this.width = 2.5});
  final Color color;
  final bool down;
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: down ? width : double.infinity, height: down ? double.infinity : width, child: CustomPaint(painter: _Dashes(color, down)));
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color, this.down);
  final Color color;
  final bool down;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = color;
    final long = down ? s.height : s.width;
    for (var x = 15.0; x < long - 12; x += 13) {
      c.drawRect(down ? Rect.fromLTWH(0, x, s.width, 7) : Rect.fromLTWH(x, 0, 7, s.height), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => false;
}

/// The place where it is played: a crowd and lights in the colours of both teams.
class Arena extends StatelessWidget {
  const Arena(this.game, {super.key, this.flash, this.sky = 0});

  /// Room the phone keeps for its clock, above the lights.
  final double sky;
  final Game game;

  /// The colour that takes over the lights when a team scores, and how strongly.
  final (Color, double)? flash;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(size: Size.infinite, painter: _Arena(colorOf(game.home), colorOf(game.away), game.sport, flash, sky)));
}

class _Arena extends CustomPainter {
  const _Arena(this.home, this.away, this.sport, this.flash, this.sky);
  final double sky;
  final Color home, away;
  final Sport sport;
  final (Color, double)? flash;

  /// A dark kit would give no light.
  static Color _bright(Color c) {
    final h = HSLColor.fromColor(c);
    return h.withLightness(h.lightness.clamp(.42, .9)).toColor();
  }

  @override
  void paint(Canvas c, Size s) {
    final r = Random(4);
    final w = s.width, h = s.height;
    final tall = h > w;
    final line = h * (tall ? .46 : .44);
    c.drawRect(Offset.zero & s, Paint()..color = C.bg);
    // Right-to-left: the first team's side is the right one.
    final a = _bright(away), b = _bright(home);
    final step = max(9.0, w / 86), rows = 9;
    const dim = [Color(0xFF3A3A42), Color(0xFF2C2C33), Color(0xFF4A4A54), Color(0xFF33333A)];
    // The whole crowd in six strokes, one for each colour.
    final crowd = <Color, List<Offset>>{};
    for (var y = 0; y < rows; y++) {
      for (var x = 0.0; x < w + step; x += step) {
        final mine = x < w / 2 ? a : b;
        final color = r.nextDouble() < .34 ? Color.lerp(mine, Colors.black, .28)! : dim[r.nextInt(4)];
        (crowd[color] ??= []).add(Offset(x + r.nextDouble() * step * .5, line - (rows - y) * step + r.nextDouble() * 4));
      }
    }
    for (final e in crowd.entries) {
      c.drawPoints(
          PointMode.points,
          e.value,
          Paint()
            ..color = e.key
            ..strokeCap = StrokeCap.round
            ..strokeWidth = step * .66);
    }
    final (near, far) = switch (sport) {
      Sport.football => (const Color(0xFF0A2413), const Color(0xFF1E5A34)),
      Sport.basketball => (const Color(0xFF2A170B), const Color(0xFFA9713C)),
      Sport.tennis => (const Color(0xFF0A1B33), const Color(0xFF2B62A6)),
    };
    final ground = Rect.fromLTRB(0, line, w, h);
    c.drawRect(ground, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [far, near]).createShader(ground));
    final stripe = Paint()..color = const Color(0x0DFFFFFF);
    for (var k = -6; k <= 6; k += 2) {
      c.drawPath(
          Path()
            ..moveTo(w / 2 + (k - .5) * w * .09, line)
            ..lineTo(w / 2 + (k + .5) * w * .09, line)
            ..lineTo(w / 2 + (k + .5) * w * .24, h)
            ..lineTo(w / 2 + (k - .5) * w * .24, h)
            ..close(),
          stripe);
    }
    final chalk = Paint()
      ..color = const Color(0x80FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2, w / 430);
    c
      ..drawLine(Offset(0, line), Offset(w, line), chalk)
      ..drawLine(Offset(w / 2, line), Offset(w / 2, h), chalk);
    if (sport == Sport.tennis) {
      for (final side in const [-1, 1]) {
        c.drawLine(Offset(w / 2 + side * w * .22, line), Offset(w / 2 + side * w * .46, h), chalk);
      }
    } else {
      c.drawOval(Rect.fromCenter(center: Offset(w / 2, line + (h - line) * (tall ? .2 : .4)), width: w * (tall ? .5 : .37), height: (h - line) * .36), chalk);
    }
    void beam(bool left, Color color) {
      final p = Path();
      if (left) {
        p
          ..moveTo(w * .038, sky + 24)
          ..lineTo(w * .55, h)
          ..lineTo(-w * .16, h);
      } else {
        p
          ..moveTo(w * .962, sky + 24)
          ..lineTo(w * 1.16, h)
          ..lineTo(w * .45, h);
      }
      p.close();
      final f = flash;
      final light = f == null ? color : Color.lerp(color, f.$1, f.$2)!;
      // White lights would drown the names in front of them.
      final calm = color.computeLuminance() > .5 ? .42 : .7;
      final strength = (calm + (f?.$2 ?? 0) * .3).clamp(0, 1).toDouble();
      c.drawPath(
          p,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(begin: left ? Alignment.topLeft : Alignment.topRight, end: left ? Alignment.bottomRight : Alignment.bottomLeft,
                colors: [light.withValues(alpha: strength), light.withValues(alpha: 0)]).createShader(Offset.zero & s));
    }

    beam(true, a);
    beam(false, b);
    final lamp = max(18.0, w * .046);
    for (final x in [lamp * .3, w - lamp * 1.3]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, sky + 12, lamp, lamp / 2), const Radius.circular(4)), Paint()..color = Colors.white);
    }
    final foot = Rect.fromLTRB(0, h * .7, w, h + 1);
    c.drawRect(foot, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [C.clear, C.bg]).createShader(foot));
  }

  @override
  bool shouldRepaint(_Arena old) => old.flash != flash || old.home != home || old.away != away;
}

/// The ticket that is printed and torn on the way into a match.
TicketParts matchTicket(Game game, String hall, {bool hidden = false, required DateTime now}) => TicketParts(
      head: 'القاعة',
      line: hall,
      top: (u) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: ClipRRect(
          borderRadius: BorderRadius.circular(6 * u),
          child: Stack(fit: StackFit.expand, children: [
            Arena(game),
            Padding(
              padding: EdgeInsets.all(16 * u),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                if (game.scored && game.at(now) != Stage.soon)
                  Score(game, size: 92 * u, hidden: hidden)
                else
                  ClockText(game.start, style: TextStyle(fontSize: 62 * u, fontWeight: FontWeight.w800, height: 1.2)),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [Crest(game.home, size: 84 * u), Crest(game.away, size: 84 * u)]),
              ]),
            ),
          ]),
        )),
        SizedBox(height: 10 * u),
        Row(children: [
          for (final (i, t) in [game.home, game.away].indexed)
            Expanded(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: i == 0 ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                    child: Text(t.name, maxLines: 1, style: TextStyle(color: C.bg, fontSize: 20 * u, fontWeight: FontWeight.w800, height: 1.5)))),
        ]),
      ]),
    );
