import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'vod_player_page.dart';
import 'widgets.dart';

const paper = C.text;

/// Stands between the ticket and the film behind it.
class Curtain {
  final _ready = Completer<void>(), _gone = Completer<void>();
  bool get gone => _gone.isCompleted;
  Future<void> get whenGone => _gone.future;
  Future<void> get whenReady => _ready.future;
  void filmReady() {
    if (!_ready.isCompleted) _ready.complete();
  }

  void lift() {
    if (!_gone.isCompleted) _gone.complete();
  }
}

/// Small sounds of the ticket. A device that can't play them stays quiet.
abstract final class TicketSound {
  static bool silent = false;
  static void play(String name) {
    if (silent) return;
    unawaited(() async {
      Player? p;
      try {
        p = Player();
        await p.setVolume(70);
        await p.open(Media('asset:///assets/sounds/$name.wav'));
        await Future<void>.delayed(const Duration(seconds: 2));
      } catch (_) {
        // Nothing to say about a missing sound.
      }
      await p?.dispose();
    }());
  }
}

/// Prints a ticket for the title, tears it, and opens the film that was getting ready behind it.
Future<void> playWithTicket(BuildContext context, Title t, {int minutes = 0}) async {
  final s = AppScope.read(context);
  final navigator = Navigator.of(context);
  if (MediaQuery.disableAnimationsOf(context)) return playTitle(context, t);
  final v = await chooseVersion(context, t);
  if (v == null || !context.mounted) return;

  final curtain = Curtain();
  showTicket(context, curtain, (torn) => FilmTicket(title: t, minutes: minutes, torn: torn), Art(t.poster, label: t.name, cacheWidth: 800));

  // The page under the ticket opens once the ticket hides the way.
  await Future<void>.delayed(const Duration(milliseconds: 350));
  if (!navigator.mounted) return;
  if (t.kind == TitleKind.movie) {
    unawaited(navigator.push(_still(VodPlayerPage(state: s, title: v, episodes: const [], index: 0, curtain: curtain))));
    return;
  }
  final d = await s.details(v);
  if (!navigator.mounted) return;
  if (d.episodes.isEmpty) {
    curtain.filmReady();
    if (context.mounted) openTitle(context, v);
    return;
  }
  unawaited(navigator.push(_still(VodPlayerPage(state: s, title: v, episodes: d.episodes, index: 0, curtain: curtain))));
}

PageRoute<void> _still(Widget page) => PageRouteBuilder<void>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child));

/// The whole show: the ticket comes out in small steps, waits for the film, tears, and its picture fills the screen.
class TicketShow extends StatefulWidget {
  const TicketShow(
      {super.key, required this.curtain, required this.onDone, required this.ticket, required this.picture, this.at});
  final Curtain curtain;
  final VoidCallback onDone;

  /// The ticket itself; the number goes from 0 to 1 while it tears.
  final Widget Function(double torn) ticket;
  final Widget picture;

  /// Holds the show at one moment, for pictures of it: 0–1 printing, 1–2 tearing, 2–3 opening.
  final double? at;
  @override
  State<TicketShow> createState() => _TicketShowState();
}

class _TicketShowState extends State<TicketShow> with TickerProviderStateMixin {
  late final _print = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  final _hurry = Completer<void>();
  bool _over = false;

  @override
  void initState() {
    super.initState();
    if (widget.at case final at?) {
      _print.value = at.clamp(0, 1);
      _tear.value = (at - 1).clamp(0, 1);
      _open.value = (at - 2).clamp(0, 1);
    } else {
      unawaited(_run());
    }
  }

  Future<void> _run() async {
    TicketSound.play('ticket_print');
    await _go(_print);
    // Long enough to read it; then as long as the film needs, within reason.
    await Future.any([
      Future.wait([Future<void>.delayed(const Duration(milliseconds: 450)), widget.curtain.whenReady]),
      Future<void>.delayed(const Duration(seconds: 9)),
      _hurry.future,
    ]);
    if (!mounted) return;
    TicketSound.play('ticket_tear');
    unawaited(HapticFeedback.mediumImpact());
    await _go(_tear);
    await _go(_open);
    _finish();
  }

  Future<void> _go(AnimationController c) async {
    if (!mounted || _hurry.isCompleted) return;
    try {
      await Future.any([c.forward().orCancel, _hurry.future]);
    } on TickerCanceled {
      // Closed half way.
    }
  }

  void _finish() {
    if (_over) return;
    _over = true;
    widget.onDone();
  }

  void _skip() {
    if (!_hurry.isCompleted) _hurry.complete();
    _finish();
  }

  @override
  void dispose() {
    if (!_hurry.isCompleted) _hurry.complete();
    _print.dispose();
    _tear.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.at == null ? _skip : null,
        child: Material(
          type: MaterialType.transparency,
          child: AnimatedBuilder(
            animation: Listenable.merge([_print, _tear, _open]),
            builder: (context, _) => LayoutBuilder(builder: (context, box) {
              final size = box.biggest;
              final w = min(380.0, size.width * .8), h = min(w * 1.52, size.height * .82);
              final wide = h / 1.52;
              final left = (size.width - wide) / 2, top = (size.height - h) / 2;
              // Nine steps, as a small printer does it.
              final out = (_print.value * 9).ceil() / 9;
              final grow = Curves.easeInOutCubic.transform(_open.value);
              final from = Rect.fromLTWH(left + wide * .05, top + wide * .05, wide * .9, h * .54);
              final rect = Rect.lerp(from, Offset.zero & size, grow)!;
              return Stack(children: [
                Positioned.fill(
                    child: ColoredBox(color: C.bg.withValues(alpha: (_print.value * 6).clamp(0, 1).toDouble()))),
                if (grow < 1)
                  Positioned(
                    left: 0,
                    top: top - 12,
                    width: size.width,
                    height: size.height - top + 12,
                    child: ClipRect(
                      child: Stack(clipBehavior: Clip.none, children: [
                        Positioned(
                            left: left,
                            top: 12 - (h + 12) * (1 - out),
                            width: wide,
                            height: h,
                            child: widget.ticket(_tear.value)),
                      ]),
                    ),
                  ),
                if (_open.value == 0)
                  Positioned(
                    left: left - 14,
                    top: top - 14,
                    width: wide + 28,
                    height: 12,
                    child: Opacity(
                      opacity: 1 - _tear.value,
                      child: const DecoratedBox(
                          decoration: BoxDecoration(
                              color: Color(0xFF5F0A11), borderRadius: BorderRadius.all(Radius.circular(6)))),
                    ),
                  ),
                if (_open.value > 0)
                  Positioned.fromRect(
                    rect: rect,
                    // The film is behind the picture, so it shows through at the end.
                    child: Opacity(
                      opacity: 1 - const Interval(.72, 1).transform(_open.value),
                      child: ClipRRect(borderRadius: BorderRadius.circular(6 * (1 - grow)), child: widget.picture),
                    ),
                  ),
              ]);
            }),
          ),
        ),
      );
}

/// A cinema ticket with the poster on it. [torn] moves the stub away.
class FilmTicket extends StatelessWidget {
  const FilmTicket({super.key, required this.title, this.minutes = 0, this.torn = 0});
  final Title title;
  final int minutes;
  final double torn;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return TornTicket(
      torn: torn,
      line: 'دخول واحد',
      foot: '${now.day}/${now.month}/${now.year}',
      top: (u) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: ClipRRect(
                borderRadius: BorderRadius.circular(6 * u),
                child: Art(title.poster, label: title.name, cacheWidth: 800))),
        SizedBox(height: 10 * u),
        Row(children: [
          Expanded(
              child: Text(title.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: C.bg, fontSize: 24 * u, fontWeight: FontWeight.w700, height: 1.4))),
          if (minutes > 0) ...[
            SizedBox(width: 12 * u),
            Text(lengthInWords(minutes), style: TextStyle(color: const Color(0xFF55524E), fontSize: 14 * u, height: 1.4)),
          ],
        ]),
      ]),
    );
  }
}

/// The paper itself: a picture above the fold, and the stub with its barcode under it.
class TornTicket extends StatelessWidget {
  const TornTicket({super.key, required this.torn, required this.top, required this.line, this.head, this.foot});
  final double torn;

  /// Drawn at the given scale.
  final Widget Function(double u) top;
  final String line;
  final String? head, foot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final u = box.maxWidth / 380;
        final faint = TextStyle(color: const Color(0xFF55524E), fontSize: 14 * u, fontWeight: FontWeight.w500, height: 1.4);
        final jump = sin((torn * 3).clamp(0, 1) * pi) * -9 * u;
        return Column(children: [
          Expanded(
            flex: 70,
            child: Transform.translate(
              offset: Offset(0, jump),
              child: ClipPath(
                clipper: TicketEdge(notch: 11 * u, torn: torn > 0),
                child: ColoredBox(
                  color: paper,
                  child: Padding(padding: EdgeInsets.fromLTRB(19 * u, 19 * u, 19 * u, 12 * u), child: top(u)),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 30,
            child: Transform.translate(
              offset: Offset(-40 * u * torn, 620 * u * torn * torn),
              child: Transform.rotate(
                angle: -.5 * torn,
                alignment: Alignment.topRight,
                child: ClipPath(
                  clipper: TicketEdge(notch: 11 * u, bottom: false),
                  child: ColoredBox(
                    color: paper,
                    child: CustomPaint(
                      painter: torn == 0 ? DashLine(C.bg, 2 * u) : null,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24 * u, vertical: 14 * u),
                        child: Row(children: [
                          Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (head case final t?) Text(t, style: faint),
                                Text(line,
                                    style: TextStyle(
                                        color: C.bg, fontSize: (head == null ? 20 : 25) * u, fontWeight: FontWeight.w700, height: 1.4)),
                                if (foot case final t?) Text(t, style: faint),
                              ]),
                          const Spacer(),
                          CustomPaint(size: Size(150 * u, 58 * u), painter: const Bars(C.bg)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]);
      });
}

/// Shows [ticket] over everything and opens [page] behind it. The page gets the curtain to wait for.
OverlayEntry showTicket(BuildContext context, Curtain curtain, Widget Function(double torn) ticket, Widget picture) {
  final s = AppScope.read(context);
  late final OverlayEntry entry;
  entry = OverlayEntry(
      builder: (_) => AppScope(
          state: s,
          child: TicketShow(
              curtain: curtain,
              onDone: () {
                curtain.lift();
                entry.remove();
                entry.dispose();
              },
              ticket: ticket,
              picture: picture)));
  Navigator.of(context).overlay!.insert(entry);
  return entry;
}

/// Opens at once, since the ticket hides the change.
PageRoute<void> stillRoute(Widget page) => _still(page);

String lengthInWords(int m) => m <= 0
    ? ''
    : m < 60
        ? '$m دقيقة'
        : '${switch (m ~/ 60) { 1 => 'ساعة', 2 => 'ساعتين', final h => '$h ساعات' }}${m % 60 == 0 ? '' : ' و${m % 60} د'}';

/// Half circles bitten out where the ticket folds, and rough paper once it is torn.
class TicketEdge extends CustomClipper<Path> {
  const TicketEdge({required this.notch, this.bottom = true, this.torn = false});
  final double notch;

  /// The fold is at the bottom of this piece, or at its top.
  final bool bottom, torn;

  @override
  Path getClip(Size s) {
    final y = bottom ? s.height : 0.0;
    final body = Path();
    if (torn && bottom) {
      const n = 26;
      final step = s.width / n;
      body
        ..moveTo(0, 8)
        ..quadraticBezierTo(0, 0, 8, 0)
        ..lineTo(s.width - 8, 0)
        ..quadraticBezierTo(s.width, 0, s.width, 8)
        ..lineTo(s.width, s.height);
      for (var i = n - 1; i >= 0; i--) {
        body.lineTo(i * step, s.height - (i.isOdd ? notch * .5 : 0));
      }
      body.close();
    } else {
      const r = Radius.circular(12);
      body.addRRect(RRect.fromRectAndCorners(Offset.zero & s,
          topLeft: bottom ? r : Radius.zero,
          topRight: bottom ? r : Radius.zero,
          bottomLeft: bottom ? Radius.zero : r,
          bottomRight: bottom ? Radius.zero : r));
    }
    final bites = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, y), radius: notch))
      ..addOval(Rect.fromCircle(center: Offset(s.width, y), radius: notch));
    return Path.combine(PathOperation.difference, body, bites);
  }

  @override
  bool shouldReclip(TicketEdge old) => old.torn != torn || old.notch != notch;
}

/// The line to tear along, at the top of what it is drawn behind.
class DashLine extends CustomPainter {
  const DashLine(this.color, this.width);
  final Color color;
  final double width;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = color
      ..strokeWidth = width;
    for (var x = 18.0; x < s.width - 18; x += 13) {
      c.drawLine(Offset(x, width / 2), Offset(min(x + 7, s.width - 18), width / 2), p);
    }
  }

  @override
  bool shouldRepaint(DashLine old) => false;
}

/// Stripes that look like a barcode; they hold nothing.
class Bars extends CustomPainter {
  const Bars(this.color);
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final r = Random(7);
    final p = Paint()..color = color;
    var x = 0.0;
    while (x < s.width - 4) {
      final w = const [2.0, 2.0, 3.0, 5.0][r.nextInt(4)] * s.width / 190;
      c.drawRect(Rect.fromLTWH(x, 0, w, s.height), p);
      x += w + const [2.0, 3.0, 4.0][r.nextInt(3)] * s.width / 190;
    }
  }

  @override
  bool shouldRepaint(Bars old) => false;
}
