import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math';

import 'package:cinema_phone/cinema_phone.dart';
import 'package:ffi/ffi.dart';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'vod_player_page.dart';
import 'widgets.dart';

const paper = C.text;

/// Stands between the ticket and the film behind it.
class Curtain {
  final _printed = Completer<void>(), _ready = Completer<void>(), _gone = Completer<void>();

  /// The ticket is out and stands still: the moment for heavy work behind it.
  Future<void> get whenPrinted => _printed.future;
  void printed() {
    if (!_printed.isCompleted) _printed.complete();
  }

  bool get gone => _gone.isCompleted;
  Future<void> get whenGone => _gone.future;
  Future<void> get whenReady => _ready.future;
  void filmReady() {
    if (!_ready.isCompleted) _ready.complete();
  }

  void lift() {
    printed();
    if (!_gone.isCompleted) _gone.complete();
  }
}

/// Small sounds of the ticket, played by the system itself so they cost nothing while the picture moves.
/// A device that can't play them stays quiet.
abstract final class TicketSound {
  static bool silent = false;
  static final _playSound = DynamicLibrary.open('winmm.dll')
      .lookupFunction<Int32 Function(Pointer<Utf16>, IntPtr, Uint32), int Function(Pointer<Utf16>, int, int)>('PlaySoundW');

  static void play(String name) {
    if (silent) return;
    try {
      if (Platform.isAndroid) {
        unawaited(CinemaPhone.sound('assets/sounds/$name.wav'));
      } else if (Platform.isWindows) {
        final file = p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets', 'assets', 'sounds', '$name.wav').toNativeUtf16();
        // From a file, without waiting for its end, and without Windows' own bell when it is missing.
        _playSound(file, 0, 0x20000 | 0x1 | 0x2);
        // The name must stay until the system has read it.
        Timer(const Duration(seconds: 3), () => calloc.free(file));
      }
    } catch (_) {
      // Nothing to say about a missing sound.
    }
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
  showTicket(context, curtain, filmTicket(t, minutes));

  // Starting a player takes the machine a moment, so it waits until nothing moves.
  await curtain.whenPrinted;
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

/// What stands on a ticket. Each part is drawn once and only moved afterwards.
class TicketParts {
  const TicketParts({required this.top, required this.line, this.head, this.foot});

  /// Drawn at the given scale.
  final Widget Function(double u) top;
  final String line;
  final String? head, foot;
}

/// The whole show: the ticket slides out, waits for the film, tears, and its picture grows into the film.
class TicketShow extends StatefulWidget {
  const TicketShow({super.key, required this.curtain, required this.onDone, required this.parts, this.at});
  final Curtain curtain;
  final VoidCallback onDone;
  final TicketParts parts;

  /// Holds the show at one moment, for pictures of it: 0–1 printing, 1–2 tearing, 2–3 opening.
  final double? at;
  @override
  State<TicketShow> createState() => _TicketShowState();
}

class _TicketShowState extends State<TicketShow> with TickerProviderStateMixin {
  late final _print = AnimationController(vsync: this, duration: const Duration(milliseconds: 480));
  late final _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  late final _slide = CurvedAnimation(parent: _print, curve: Curves.easeOutCubic);
  late final _dark = CurvedAnimation(parent: _print, curve: const Interval(0, .4));
  late final _light = ReverseAnimation(CurvedAnimation(parent: _open, curve: const Interval(.3, .95)));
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
      // After the first frame, which has the most to do.
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
    }
  }

  Future<void> _run() async {
    TicketSound.play('ticket_print');
    await _go(_print);
    widget.curtain.printed();
    // It tears at once. A film that is still on its way says so by itself in the player.
    await Future.any([
      Future.wait([Future<void>.delayed(const Duration(milliseconds: 120)), widget.curtain.whenReady]),
      Future<void>.delayed(const Duration(milliseconds: 380)),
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
    _slide.dispose();
    _dark.dispose();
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
          child: LayoutBuilder(builder: (context, box) {
            final size = box.biggest;
            final w = min(min(380.0, size.width * .8), size.height * .82 / 1.52), h = w * 1.52;
            final left = (size.width - w) / 2, top = (size.height - h) / 2;
            final u = w / 380, upper = h * .7;
            // Where the picture is on the ticket, and how much it has to grow to cover the screen.
            final picture = Rect.fromLTWH(w * .05, w * .05, w * .9, upper - w * .05 - 56 * u);
            final grown = max(size.width / picture.width, size.height / picture.height) * 1.04;
            final move = Offset(0, size.height / 2 - (top + picture.center.dy));

            final whole = RepaintBoundary(child: TicketTop(widget.parts, u: u));
            final rough = RepaintBoundary(child: TicketTop(widget.parts, u: u, torn: true));
            final stub = RepaintBoundary(child: TicketStub(widget.parts, u: u));
            return Stack(children: [
              Positioned.fill(child: FadeTransition(opacity: _dark, child: FadeTransition(opacity: _light, child: const ColoredBox(color: C.bg)))),
              Positioned.fill(
                child: ClipRect(
                  clipper: _Slot(top - 2, _print),
                  child: AnimatedBuilder(
                    animation: _slide,
                    builder: (_, child) => Transform.translate(offset: Offset(0, -(h + 6) * (1 - _slide.value)), child: child),
                    child: Stack(children: [
                      Positioned(
                        left: left,
                        top: top + upper,
                        width: w,
                        height: h - upper,
                        child: AnimatedBuilder(
                          animation: _tear,
                          builder: (_, child) {
                            final t = _tear.value;
                            if (t == 1) return const SizedBox.shrink();
                            return Transform.translate(
                                offset: Offset(-46 * u * t, size.height * .62 * t * t),
                                child: Transform.rotate(angle: -.55 * t, alignment: Alignment.topRight, child: child));
                          },
                          child: stub,
                        ),
                      ),
                      Positioned(
                        left: left,
                        top: top,
                        width: w,
                        height: upper,
                        child: FadeTransition(
                          opacity: _light,
                          child: AnimatedBuilder(
                            animation: Listenable.merge([_tear, _open]),
                            builder: (_, child) {
                              final jump = sin((_tear.value * 2.4).clamp(0, 1) * pi) * -10 * u;
                              final g = Curves.easeInCubic.transform(_open.value);
                              return Transform.translate(
                                offset: move * g + Offset(0, jump),
                                child: Transform.scale(
                                    scale: 1 + (grown - 1) * g,
                                    alignment: Alignment((picture.center.dx / w) * 2 - 1, (picture.center.dy / upper) * 2 - 1),
                                    child: child),
                              );
                            },
                            child: AnimatedBuilder(
                              animation: _tear,
                              // Both stand ready, so tearing only changes which one is seen.
                              builder: (_, __) => Stack(fit: StackFit.expand, children: [
                                Offstage(offstage: _tear.value > 0, child: whole),
                                Offstage(offstage: _tear.value == 0, child: rough),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
              Positioned(
                left: left - 14,
                top: top - 14,
                width: w + 28,
                height: 12,
                child: FadeTransition(
                  opacity: ReverseAnimation(_tear),
                  child: const DecoratedBox(
                      decoration: BoxDecoration(color: Color(0xFF5F0A11), borderRadius: BorderRadius.all(Radius.circular(6)))),
                ),
              ),
            ]);
          }),
        ),
      );
}

/// Hides what has not come out of the slot yet. Once the ticket is out nothing is hidden.
class _Slot extends CustomClipper<Rect> {
  const _Slot(this.y, this.print) : super(reclip: print);
  final double y;
  final Animation<double> print;
  @override
  Rect getClip(Size s) =>
      print.isCompleted || print.value == 1 ? Rect.fromLTRB(-s.width, -s.height, s.width * 2, s.height * 2) : Rect.fromLTRB(0, y, s.width, s.height);
  @override
  bool shouldReclip(_Slot old) => old.y != y;
}

/// The paper above the fold.
class TicketTop extends StatelessWidget {
  const TicketTop(this.parts, {super.key, required this.u, this.torn = false});
  final TicketParts parts;
  final double u;
  final bool torn;
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: TicketEdge(notch: 11 * u, torn: torn),
        child: ColoredBox(color: paper, child: Padding(padding: EdgeInsets.fromLTRB(19 * u, 19 * u, 19 * u, 12 * u), child: parts.top(u))),
      );
}

/// The part that is torn off, with the barcode.
class TicketStub extends StatelessWidget {
  const TicketStub(this.parts, {super.key, required this.u});
  final TicketParts parts;
  final double u;
  @override
  Widget build(BuildContext context) {
    final faint = TextStyle(color: const Color(0xFF55524E), fontSize: 14 * u, fontWeight: FontWeight.w500, height: 1.4);
    return ClipPath(
      clipper: TicketEdge(notch: 11 * u, bottom: false),
      child: ColoredBox(
        color: paper,
        child: CustomPaint(
          painter: DashLine(C.bg, 2 * u),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24 * u, vertical: 14 * u),
            child: Row(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                if (parts.head case final t?) Text(t, style: faint),
                Text(parts.line,
                    style: TextStyle(color: C.bg, fontSize: (parts.head == null ? 20 : 25) * u, fontWeight: FontWeight.w700, height: 1.4)),
                if (parts.foot case final t?) Text(t, style: faint),
              ]),
              const Spacer(),
              CustomPaint(size: Size(150 * u, 58 * u), painter: const Bars(C.bg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A cinema ticket with the poster on it.
TicketParts filmTicket(Title t, int minutes) {
  final now = DateTime.now();
  return TicketParts(
    line: 'دخول واحد',
    foot: '${now.day}/${now.month}/${now.year}',
    top: (u) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: ClipRRect(borderRadius: BorderRadius.circular(6 * u), child: Art(t.poster, label: t.name, cacheWidth: 600))),
      SizedBox(height: 10 * u),
      Row(children: [
        Expanded(
            child: Text(t.name,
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

/// Shows a ticket over everything, while the page to open gets ready behind it.
void showTicket(BuildContext context, Curtain curtain, TicketParts parts) {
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
              parts: parts)));
  Navigator.of(context).overlay!.insert(entry);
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
