import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import '../sync/visit.dart';
import 'cinema_front.dart';
import 'first_run.dart' show Avatar;
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'street_page.dart' show posterOf;
import 'ticket.dart';
import 'vod_player_page.dart';
import 'widgets.dart';

/// Walks into a friend's cinema.
Future<void> enterHall(BuildContext context, Viewer host) => push(context, HallDoorPage(host: host));

/// At the open door: the film is found and set to the friend's moment, step by step, then the ticket tears.
class HallDoorPage extends StatefulWidget {
  const HallDoorPage({super.key, required this.host, this.choose = false, this.posed, this.maybe});
  final Viewer host;

  /// The film opened last was the wrong one: asks which it is.
  final bool choose;

  /// What a drawn picture shows, without a server.
  final (VisitStep, String?)? posed;
  final List<Title>? maybe;
  @override
  State<HallDoorPage> createState() => _HallDoorPageState();
}

class _HallDoorPageState extends State<HallDoorPage> {
  Visit? _visit;
  bool _handed = false, _chosen = false;

  @override
  void initState() {
    super.initState();
    if (widget.posed == null) unawaited(_enter());
  }

  void _drawn() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _visit?.removeListener(_drawn);
    if (!_handed) _visit?.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final s = AppScope.read(context);
    final old = _visit;
    final v = _visit = Visit(s, widget.host, choose: widget.choose && !_chosen)..addListener(_drawn);
    old
      ?..removeListener(_drawn)
      ..dispose();
    if (!await v.enter() || !mounted || v != _visit) return;
    final f = v.found!, seconds = v.show!.about.seconds;
    final curtain = Curtain();
    final navigator = Navigator.of(context);
    showTicket(context, curtain, filmTicket(f.title, seconds ~/ 60));
    await curtain.whenPrinted;
    if (!mounted) return curtain.filmReady();
    _handed = true;
    v.removeListener(_drawn);
    unawaited(navigator.pushReplacement(
        stillRoute(VodPlayerPage(state: s, title: f.title, episodes: f.episodes, index: f.index, visit: v, curtain: curtain))));
  }

  void _choose(Title t) {
    _visit?.remember(t);
    _chosen = true;
    unawaited(_enter());
  }

  Widget _line(VisitStep s, VisitStep now, bool stuck) {
    final done = s.index < now.index, here = s == now;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox.square(
          dimension: 24,
          child: done
              ? const Icon(Icons.check_rounded, size: 24, color: Color(0xFFFFF1C9))
              : here && stuck
                  ? const Icon(Icons.close_rounded, size: 24, color: C.redText)
                  : here
                      ? const Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2.6, color: Color(0xFFFFF1C9)))
                      : const Icon(Icons.circle, size: 9, color: Color(0xFF55525B)),
        ),
        const SizedBox(width: 12),
        Expanded(
            child: Text(s.label,
                style: TextStyle(
                    fontSize: 15.5, height: 1.4, fontWeight: here ? FontWeight.w700 : FontWeight.w500, color: done || here ? C.text : C.muted))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), phone = Phone.of(context), v = _visit;
    final step = widget.posed?.$1 ?? v?.step ?? VisitStep.film, problem = widget.posed == null ? v?.problem : widget.posed!.$2;
    final show = v?.show, name = app.profileName;
    final maybe = problem == null ? null : widget.maybe ?? v?.maybe;
    final steps = Container(
      width: maybe != null ? (phone ? 350 : 410) : phone ? 290 : 300,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (maybe == null || !phone) for (final s in VisitStep.values) _line(s, step, problem != null),
        if (problem != null) ...[
          if (maybe == null || !phone) const Divider(color: C.line, height: 20),
          Text(problem, style: const TextStyle(fontSize: 15, height: 1.6)),
          const SizedBox(height: 12),
          if (maybe != null) ...[
            ChooseTitle(maybe: maybe, kind: show?.about.kind ?? TitleKind.movie, height: phone ? 230 : 330, onPick: _choose),
            const SizedBox(height: 12),
          ],
          Row(children: [
            Expanded(child: Btn('جرب مرة ثانية', () => unawaited(_enter()), height: 44)),
            const SizedBox(width: 8),
            TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('ارجع')),
          ]),
          const SizedBox(height: 6),
        ],
      ]),
    );
    return Scaffold(
      body: LayoutBuilder(builder: (context, box) {
        final ground = box.maxHeight - (phone ? 262 : 70);
        final height = phone ? ground * .88 : ground * 1.1, width = phone ? box.maxWidth * 1.1 : min(height * .82, box.maxWidth * .56);
        return Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned.fill(child: NightSky(ground: ground)),
          Positioned(
            top: 0,
            bottom: 0,
            left: (box.maxWidth - width) / 2,
            width: width,
            // Leans in, as if walking up to it.
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: .9, end: 1),
              duration: motion(context, 700) + const Duration(milliseconds: 1),
              curve: Curves.easeOutCubic,
              builder: (_, k, child) => Transform.scale(scale: k, alignment: Alignment.bottomCenter, child: child),
              child: CinemaFront(
                  width: width,
                  ground: ground,
                  height: height,
                  of: widget.host,
                  lit: true,
                  open: true,
                  words: name.isEmpty ? 'أهلاً' : 'أهلاً $name',
                  small: '${widget.host.name} ينتظرك جوّه',
                  poster: show == null ? '' : posterOf(app, show.about),
                  inside: [widget.host]),
            ),
          ),
          if (phone)
            Positioned(left: 0, right: 0, bottom: 30, child: Center(child: steps))
          else
            Positioned(left: max(24, (box.maxWidth - width) / 4 - 150), bottom: 96, child: steps),
          PositionedDirectional(
              top: phone ? topOf(context) + 8 : 24,
              start: phone ? 14 : 32,
              child: RoundButton(Icons.arrow_back, 'ارجع للشارع', () => Navigator.of(context).maybePop(), color: C.raised)),
        ]);
      }),
    );
  }
}

/// The viewer's own titles that may be the friend's film, and a search for when none of them is.
class ChooseTitle extends StatefulWidget {
  const ChooseTitle({super.key, required this.maybe, required this.kind, required this.height, required this.onPick});
  final List<Title> maybe;
  final TitleKind kind;
  final double height;
  final ValueChanged<Title> onPick;
  @override
  State<ChooseTitle> createState() => _ChooseTitleState();
}

class _ChooseTitleState extends State<ChooseTitle> {
  final _text = TextEditingController();
  Timer? _typing;
  List<Title>? _found;

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _look(String v) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      final s = AppScope.read(context);
      setState(() => _found = v.trim().isEmpty ? null : s.searchTitles(v).where((t) => t.kind == widget.kind).take(40).toList());
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = _found ?? widget.maybe, s = AppScope.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
          controller: _text,
          onChanged: _look,
          decoration: const InputDecoration(hintText: 'دوّر باشتراكك', prefixIcon: Icon(Icons.search_rounded), isDense: true)),
      const SizedBox(height: 8),
      if (list.isEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(_found == null ? 'اكتب اسمه مثل ما مكتوب عندك' : 'ماكو شي بهذا الاسم',
                textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 14)))
      else
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.height),
          child: Material(
            type: MaterialType.transparency,
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: list.length,
              itemBuilder: (_, i) {
                final t = list[i], raw = t.rawName.isEmpty ? t.name : t.rawName, year = t.year;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  leading: SizedBox(width: 38, height: 56, child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Art(t.poster))),
                  title: Text(raw, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, height: 1.4)),
                  subtitle: Text([if (year != null) '$year', s.shelf(t.kind).categoryNames[t.categoryId] ?? ''].where((x) => x.isNotEmpty).join('، '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: C.muted)),
                  onTap: () => widget.onPick(t),
                );
              },
            ),
          ),
        ),
    ]);
  }
}

/// Heads as they look from the row behind: each by its picture.
void _head(Canvas c, String kind, Offset at, double s, Paint p) {
  void round(double x, double y, double r) => c.drawCircle(at + Offset(x * s, y * s), r * s, p);
  void point(double side, double tall) => c.drawPath(
      Path()..addPolygon([for (final (x, y) in [(.5, -.1), (.45, -tall), (.06, -.43)]) at + Offset(side * x * s, y * s)], true), p);
  switch (kind) {
    case 'monkey':
      round(-.53, -.14, .17);
      round(.53, -.14, .17);
    case 'bear' || 'panda' || 'tiger':
      round(-.36, -.38, .19);
      round(.36, -.38, .19);
    case 'lion':
      for (var i = 0; i < 9; i++) {
        round(-.52 * cos(pi * i / 8), -.52 * sin(pi * i / 8) - .02, .17);
      }
    case 'fox' || 'wolf':
      point(-1, .82);
      point(1, .82);
    case 'cat':
      point(-1, .7);
      point(1, .7);
    case 'owl':
      point(-1, .62);
      point(1, .62);
    case 'rabbit':
      for (final side in const [-1.0, 1.0]) {
        c
          ..save()
          ..translate(at.dx + side * .2 * s, at.dy - .4 * s)
          ..rotate(side * .14)
          ..drawOval(Rect.fromCenter(center: Offset(0, -.4 * s), width: .26 * s, height: .92 * s), p)
          ..restore();
      }
    case 'popcorn':
      for (final (x, y) in const [(-.3, -.42), (0.0, -.54), (.3, -.42), (-.14, -.3), (.16, -.3)]) {
        round(x, y, .19);
      }
  }
  c.drawCircle(at, .5 * s, p);
}

class _SeatsPainter extends CustomPainter {
  _SeatsPainter(this.who, this.rim, {this.lights = false});
  final List<String> who;
  final Color rim;
  final bool lights;

  /// The middle of each guest's seat, in a row that fills the width.
  static List<double> places(double width, int n, double gap) =>
      [for (var i = 0; i < n; i++) width / 2 + ((n - 1) / 2 - i) * gap];

  @override
  void paint(Canvas c, Size s) {
    final h = s.height, gap = h * .86, w = gap * .9, top = h * .56;
    final fill = Paint()..color = lights ? const Color(0xFF8E1520) : const Color(0xFF050506);
    final edge = Paint()..color = lights ? const Color(0xFFC9303B) : rim;
    final taken = places(s.width, who.length, gap);
    if (!lights) {
      for (final (i, x) in taken.indexed) {
        final at = Offset(x, top - w * .16);
        _head(c, who[i], at.translate(0, -2.4), w * .62, edge);
        _head(c, who[i], at, w * .62, fill);
      }
    }
    final first = taken.isEmpty ? s.width / 2 : taken.last;
    for (var x = first - (first / gap).ceil() * gap; x < s.width + gap; x += gap) {
      Path back(double y) => Path()
        ..moveTo(x - w / 2, h + 4)
        ..lineTo(x - w / 2, y + w * .2)
        ..quadraticBezierTo(x - w / 2, y, x - w * .28, y)
        ..lineTo(x + w * .28, y)
        ..quadraticBezierTo(x + w / 2, y, x + w / 2, y + w * .2)
        ..lineTo(x + w / 2, h + 4)
        ..close();
      c
        ..drawPath(back(top - 2), edge)
        ..drawPath(back(top), fill);
    }
  }

  @override
  bool shouldRepaint(_SeatsPainter o) => o.lights != lights || o.rim != rim || o.who.join() != who.join();
}

/// The first row, seen from behind, with everyone in his seat.
class HallRow extends StatelessWidget {
  const HallRow({super.key, required this.who, this.lights = false, this.height = 170});

  /// The host first.
  final List<Viewer> who;
  final bool lights;
  final double height;
  @override
  Widget build(BuildContext context) {
    final list = who.take(6).toList(), gap = height * .86;
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (_, box) => Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
              child: RepaintBoundary(
                  child: CustomPaint(
                      painter: _SeatsPainter([for (final v in list) v.avatar], list.isEmpty ? C.muted : Glow.of(list.first.id).deep, lights: lights)))),
          for (final (i, x) in _SeatsPainter.places(box.maxWidth, list.length, gap).indexed) ...[
            if (lights)
              Positioned(
                  left: x - height * .22, top: height * .2, child: Avatar(list[i].avatar, size: height * .44, ring: const Color(0xFF2A0A0E))),
            Positioned(
                left: x - gap * .42,
                width: gap * .84,
                bottom: height * .08,
                child: Text(list[i].name,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: (height * .085).clamp(11.0, 15.0), fontWeight: FontWeight.w700))),
          ],
        ]),
      ),
    );
  }
}

/// The lights of the hall come on while the host has stopped the film.
class HallLights extends StatelessWidget {
  const HallLights({super.key, required this.who});
  final List<Viewer> who;
  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context), row = phone ? 104.0 : 176.0;
    return Stack(fit: StackFit.expand, children: [
      const RepaintBoundary(child: CustomPaint(painter: _Curtains())),
      Positioned.fill(
        bottom: row * .7,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${who.first.name} وكّف الفلم', textAlign: TextAlign.center, style: TextStyle(fontSize: phone ? 28 : 44, fontWeight: FontWeight.w800, height: 1.4)),
          const SizedBox(height: 6),
          Text('الضوة تنطفي من يكمل', style: TextStyle(fontSize: phone ? 15 : 18, color: const Color(0xFFE6E1DB), height: 1.5)),
        ]),
      ),
      Positioned(left: 0, right: 0, bottom: 0, child: HallRow(who: who, lights: true, height: row)),
    ]);
  }
}

class _Curtains extends CustomPainter {
  const _Curtains();
  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = const Color(0x8C0A0A0C));
    final side = s.width * .15, fold = side / 8;
    for (final left in const [true, false]) {
      for (var i = 0; i < 16; i++) {
        final x = left ? i * fold / 2 : s.width - (i + 1) * fold / 2;
        c.drawRect(Rect.fromLTWH(x, 0, fold / 2 + .6, s.height), Paint()..color = i.isEven ? const Color(0xFF7E121B) : const Color(0xFF4B0A10));
      }
      final x = left ? side / 2 : s.width - side / 2, r = side * .16;
      c.drawPath(
          Path()..addPolygon([Offset(x - r, 40), Offset(x + r, 40), Offset(x + side * .7, s.height * .66), Offset(x - side * .7, s.height * .66)], true),
          Paint()
            ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x80FFE3A6), Color(0x00FFE3A6)])
                .createShader(Rect.fromLTRB(x - side, 40, x + side, s.height * .66)));
      c
        ..drawPath(Path()..addPolygon([Offset(x - r * .6, 24), Offset(x + r * .6, 24), Offset(x + r, 40), Offset(x - r, 40)], true), Paint()..color = const Color(0xFF6B1018))
        ..drawOval(Rect.fromCenter(center: Offset(x, 41), width: r * 1.6, height: 9), Paint()..color = const Color(0xFFFFF1C9));
    }
  }

  @override
  bool shouldRepaint(_Curtains o) => false;
}
