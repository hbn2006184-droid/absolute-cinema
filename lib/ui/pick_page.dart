import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/suggest.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'ticket.dart';
import 'widgets.dart';
import 'window.dart';

const _lamp = Color(0xFFFFF1C9), _gold = Color(0xFFFFD98A);

void openPick(BuildContext context, {Taste? taste}) {
  if (taste != null) AppScope.read(context).suggest.ask(taste: taste);
  unawaited(push(context, const EscapeOut(child: PickPage())));
}

/// The front of a cinema: a sign whose words the viewer changes, and three posters under it.
class PickPage extends StatefulWidget {
  const PickPage({super.key, this.posed, this.open});

  /// Shown instead of a real search, for pictures of the page.
  final List<Suggestion>? posed;
  final int? open;
  @override
  State<PickPage> createState() => _PickPageState();
}

class _PickPageState extends State<PickPage> {
  late final Suggest _suggest = AppScope.read(context).suggest;
  List<Suggestion?> _board = const [null, null, null];
  final _minutes = <String, int>{};
  bool _looking = true, _going = false;
  int _asked = 0;
  late int? _open = widget.open;
  final _pages = PageController(viewportFraction: .56, initialPage: 1);

  @override
  void initState() {
    super.initState();
    if (widget.posed case final p?) {
      _board = p;
      _looking = false;
      for (final (i, x) in p.indexed) {
        _minutes[x.title.key] = 112 + i * 3;
      }
    } else {
      unawaited(_fill());
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _fill() async {
    final id = ++_asked;
    setState(() => _looking = true);
    final list = await _suggest.next(3);
    if (!mounted || id != _asked) return;
    setState(() {
      _board = list;
      _looking = false;
    });
    list.forEach(_time);
  }

  /// The length is not in the list, so each card asks for its own.
  void _time(Suggestion p) => unawaited(() async {
        final d = await AppScope.read(context).details(p.title);
        final m = d.minutes > 0 ? d.minutes : (d.episodes.firstOrNull?.seconds ?? 0) ~/ 60;
        if (mounted && m > 0) setState(() => _minutes[p.title.key] = m);
      }());

  Future<void> _change(int i) async {
    final id = _asked;
    final one = await _suggest.next(1, besides: _board.nonNulls.map((p) => p.title.key).toList());
    if (!mounted || id != _asked || one.isEmpty || i >= _board.length) return;
    setState(() => _board = [..._board]..[i] = one.first);
    _time(one.first);
  }

  void _ask({TitleKind? kind, Taste? taste, Span? span, Tongue? tongue, Era? era, Subject? subject, Fame? fame}) {
    _suggest.ask(kind: kind, taste: taste, span: span, tongue: tongue, era: era, subject: subject, fame: fame);
    setState(() => _open = null);
    unawaited(_fill());
  }

  Future<void> _play(Suggestion p) async {
    if (_going) return;
    setState(() => _going = true);
    await playWithTicket(context, p.title, minutes: _minutes[p.title.key] ?? 0);
    // The bulbs keep running until the ticket is out.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) setState(() => _going = false);
  }

  /// [plain] words of the second line stay quiet until they narrow something.
  Widget _word(int at, String text, {bool? plain}) {
    final phone = Phone.of(context);
    final on = _open == at;
    final second = plain != null, quiet = (plain ?? false) && !on;
    return Semantics(
      expanded: on,
      child: Lift(
        radius: 8,
        scale: 1.03,
        child: FilledButton(
          onPressed: () => setState(() => _open = on ? null : at),
          style: FilledButton.styleFrom(
            backgroundColor: quiet ? const Color(0xFFE4DDD2) : C.red,
            foregroundColor: quiet ? C.bg : Colors.white,
            minimumSize: Size(48, second ? 42 : (phone ? 44 : 50)),
            padding: EdgeInsets.symmetric(horizontal: phone ? 13 : (second ? 14 : 18)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            textStyle: TextStyle(fontFamily: 'Alexandria', fontWeight: second ? FontWeight.w700 : FontWeight.w800, fontSize: second ? (phone ? 15 : 17) : (phone ? 18 : 24)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // The new word turns over, like the letters of an old sign.
            AnimatedSwitcher(
              duration: motion(context, 260),
              transitionBuilder: (child, a) => AnimatedBuilder(
                  animation: a,
                  child: child,
                  builder: (_, c) => Transform(
                      alignment: Alignment.center, transform: Matrix4.rotationX((1 - a.value) * pi / 2), child: c)),
              child: Text(text, key: ValueKey(text)),
            ),
            SizedBox(width: phone ? 4 : 8),
            Icon(on ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: phone || second ? 22 : 26),
          ]),
        ),
      ),
    );
  }

  Widget _sign() {
    final phone = Phone.of(context);
    return Column(children: [
      MovingBulbs(
        fast: _going || _looking,
        child: Container(
          width: double.infinity,
          margin: EdgeInsets.all(phone ? 20 : 22),
          padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 24, vertical: phone ? 11 : 22),
          decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(6)),
          child: Column(children: [
            Text('شنو نشوف الليلة؟',
                textAlign: TextAlign.center,
                style: TextStyle(color: C.bg, fontSize: phone ? 25 : 38, fontWeight: FontWeight.w800, height: 1.35)),
            SizedBox(height: phone ? 8 : 16),
            Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: phone ? 8 : 14,
                runSpacing: phone ? 2 : 10,
                children: [
                  Text('أريد',
                      style: TextStyle(color: C.bg, fontSize: phone ? 19 : 27, fontWeight: FontWeight.w800)),
                  _word(0, _suggest.kind.label),
                  _word(1, _suggest.taste.name),
                  _word(3, _suggest.tongue.name),
                  _word(2, _suggest.span.name),
                ]),
            SizedBox(height: phone ? 10 : 14),
            _second(phone),
          ]),
        ),
      ),
      FractionallySizedBox(
          widthFactor: .85,
          child: Container(
              height: phone ? 11 : 15,
              decoration: const BoxDecoration(
                  color: Color(0xFF5F0A11), borderRadius: BorderRadius.vertical(bottom: Radius.circular(9))))),
    ]);
  }

  Widget _second(bool phone) {
    final s = _suggest;
    final words = [
      _word(4, s.era.name, plain: s.era == eras.first),
      _word(5, s.subject.name, plain: s.subject == subjects.first),
      _word(6, s.fame.label, plain: s.fame == Fame.known),
      if (s.narrowed)
        TextButton.icon(
            onPressed: () => _ask(era: eras.first, subject: subjects.first, fame: Fame.known),
            style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF7E121B),
                minimumSize: const Size(48, 42),
                textStyle: const TextStyle(fontFamily: 'Alexandria', fontSize: 15, fontWeight: FontWeight.w700)),
            icon: const Icon(Icons.close_rounded, size: 20),
            label: const Text('شيلهن')),
    ];
    return phone
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [for (final (i, w) in words.indexed) ...[if (i > 0) const SizedBox(width: 8), w]]))
        : Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 10, children: words);
  }

  Widget _choices() {
    final list = switch (_open) {
      0 => [for (final k in TitleKind.values) (k.label, k == _suggest.kind, () => _ask(kind: k))],
      1 => [for (final t in tastes) (t.name, identical(t, _suggest.taste), () => _ask(taste: t))],
      2 => [for (final s in spansOf(_suggest.kind)) (s.name, s.name == _suggest.span.name, () => _ask(span: s))],
      3 => [for (final t in tongues) (t.name, identical(t, _suggest.tongue), () => _ask(tongue: t))],
      4 => [for (final e in eras) (e.name, identical(e, _suggest.era), () => _ask(era: e))],
      5 => [for (final x in subjects) (x.name, identical(x, _suggest.subject), () => _ask(subject: x))],
      6 => [for (final f in Fame.values) (f.label, f == _suggest.fame, () => _ask(fame: f))],
      _ => const <(String, bool, VoidCallback)>[],
    };
    return AnimatedSize(
      duration: motion(context, 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: list.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                for (final (text, on, tap) in list) Choice(text, on: on, onTap: tap),
              ]),
            ),
    );
  }

  Widget _poster(Suggestion? p, double width) => LitCase(
        lit: p != null && !_looking,
        width: width,
        child: AnimatedSwitcher(
          duration: motion(context, 420),
          transitionBuilder: (child, a) => AnimatedBuilder(
              animation: a,
              child: child,
              builder: (_, c) => Transform.scale(scaleX: Curves.easeOut.transform((a.value * 2 - 1).clamp(0, 1)), child: c)),
          child: p == null || _looking
              ? const SizedBox.expand(key: ValueKey('empty'), child: ColoredBox(color: C.panel))
              : Pop(
                  key: ValueKey(p.title.key),
                  label: p.title.name,
                  radius: 6,
                  scale: 1,
                  onTap: () => openTitle(context, p.title),
                  child: SizedBox.expand(child: Art(p.poster, label: p.title.name, cacheWidth: 600))),
        ),
      );

  Widget _about(Suggestion p, int i) {
    final phone = Phone.of(context);
    final m = _minutes[p.title.key] ?? 0;
    return Column(children: [
      Text(p.title.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.4)),
      const SizedBox(height: 5),
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
        const Icon(Icons.star_rounded, size: 20, color: Color(0xFFF4C542)),
        Text(p.rating.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        Text(
            [
              if (p.votes > 0) 'من ${_count(p.votes)} تقييم${p.imdb ? ' IMDb' : ''}',
              if (m > 0) p.title.kind == TitleKind.series ? 'الحلقة ${lengthInWords(m)}' : lengthInWords(m),
            ].join('، '),
            style: const TextStyle(color: Color(0xFFC9C5C1), fontSize: 14)),
      ]),
      const SizedBox(height: 5),
      Text(p.why,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _gold, fontSize: 14, height: 1.6)),
      SizedBox(height: phone ? 14 : 16),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(flex: 5, child: Btn('شغّله', () => unawaited(_play(p)), icon: Icons.play_arrow_rounded, height: 46, wide: phone)),
        const SizedBox(width: 9),
        Flexible(flex: 3, child: Btn('غيره', () => unawaited(_change(i)), tone: Tone.quiet, height: 46, wide: phone)),
        const SizedBox(width: 9),
        Flexible(
            flex: 3,
            child: Btn('شفته', () {
              unawaited(AppScope.read(context).setSeen(p.title, true));
              unawaited(_change(i));
            }, tone: Tone.quiet, height: 46, wide: phone)),
      ]),
    ]);
  }

  /// Small enough on a phone that the buttons under it need no scrolling.
  double get _small => (118 + (MediaQuery.sizeOf(context).height - 844) * .6).clamp(104, 230);

  static String _count(int n) => n < 1000 ? '$n' : n < 1000000 ? '${n ~/ 1000} ألف' : '${(n / 1000000).toStringAsFixed(1)} مليون';

  Widget _nothing() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 30),
        child: Column(children: [
          const Text('ما لقينا شي زين بهذا الطلب', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('الطلب ضيق هواي. غيّر كلمة باللوحة، أو جرب "أي لغة" و"أي وقت"', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 16)),
          const SizedBox(height: 20),
          if (_suggest.narrowed)
            Btn('شيل فلاتر السنة والقصة والتقييم', () => _ask(era: eras.first, subject: subjects.first, fame: Fame.known), tone: Tone.quiet)
          else
            Btn('جرب مرة ثانية', () => unawaited(_fill()), tone: Tone.quiet),
        ]),
      );

  Widget _posters() {
    if (!_looking && _board.isEmpty) return _nothing();
    final board = _looking ? const <Suggestion?>[null, null, null] : _board;
    if (!Phone.of(context)) {
      return LayoutBuilder(builder: (context, box) {
        final each = min(360.0, box.maxWidth / 3);
        // Smaller on a low screen, so that the button under them stays in sight.
        final room = (240 - max(0, 1040 - MediaQuery.sizeOf(context).height) / 1.5).clamp(165.0, 240.0);
        final poster = min(room, each - 60);
        return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, p) in board.indexed)
            SizedBox(
              width: each,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(children: [
                  _poster(p, poster),
                  const SizedBox(height: 18),
                  if (p != null) _about(p, i) else const SizedBox(height: 150),
                ]),
              ),
            ),
        ]);
      });
    }
    return AnimatedBuilder(
      animation: _pages,
      builder: (context, _) {
        final at = (_pages.hasClients && _pages.position.haveDimensions ? _pages.page ?? 1.0 : 1.0).clamp(0, board.length - 1).toDouble();
        final i = at.round();
        return Column(children: [
          SizedBox(
            height: _small * 1.5 + 44,
            child: PageView.builder(
              controller: _pages,
              itemCount: board.length,
              clipBehavior: Clip.none,
              itemBuilder: (_, n) {
                final far = (at - n).abs().clamp(0, 1).toDouble();
                return Center(
                  child: Transform.scale(
                    scale: 1 - far * .14,
                    child: Opacity(opacity: 1 - far * .5, child: _poster(board[n], _small)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var n = 0; n < board.length; n++)
              AnimatedContainer(
                  duration: motion(context, 160),
                  width: n == i ? 22 : 8,
                  height: 8,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                      color: n == i ? C.bright : const Color(0xFF55555C), borderRadius: BorderRadius.circular(4))),
          ]),
          const SizedBox(height: 12),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padOf(context)),
            child: board[i] == null ? const SizedBox(height: 170) : _about(board[i]!, i),
          ),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    final pad = padOf(context);
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.only(top: topOf(context) + (phone ? 6 : 26), bottom: 30 + MediaQuery.paddingOf(context).bottom),
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(children: [
              RoundButton(Icons.arrow_back_rounded, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), color: C.panel),
            ]),
          ),
          SizedBox(height: phone ? 10 : 16),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1060),
              child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 24),
                  child: Column(children: [_sign(), _choices()])),
            ),
          ),
          SizedBox(height: phone ? 18 : 36),
          Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1160), child: _posters())),
          if (_looking || _board.isNotEmpty) ...[
            SizedBox(height: phone ? 16 : 30),
            Center(
                child: Btn('بدّل الثلاثة', _looking ? null : () => unawaited(_fill()),
                    icon: Icons.refresh_rounded, tone: Tone.quiet, height: phone ? 46 : 52)),
          ],
        ],
      ),
    );
  }
}

/// A frame with a lamp on top, like the ones beside a cinema's door.
class LitCase extends StatelessWidget {
  const LitCase({super.key, required this.lit, required this.width, required this.child});
  final bool lit;
  final double width;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
            duration: motion(context, 240),
            width: width * .6,
            height: 8,
            decoration: BoxDecoration(
                color: lit ? _lamp : C.raised, borderRadius: const BorderRadius.vertical(top: Radius.circular(5)))),
        AnimatedContainer(
          duration: motion(context, 240),
          width: width,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFF2A2A2F),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF45454C), width: 2),
            boxShadow: [BoxShadow(color: _gold.withValues(alpha: lit ? .26 : 0), blurRadius: lit ? 46 : 0)],
          ),
          child: AspectRatio(
              aspectRatio: 2 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(6), child: child)),
        ),
      ]);
}

/// A red frame with bulbs that take turns.
class MovingBulbs extends StatefulWidget {
  const MovingBulbs({super.key, required this.child, this.fast = false});
  final Widget child;
  final bool fast;
  @override
  State<MovingBulbs> createState() => _MovingBulbsState();
}

class _MovingBulbsState extends State<MovingBulbs> {
  /// One step at a time: the sign needs no more drawing than that.
  final _step = ValueNotifier(0);
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _timer = Timer.periodic(Duration(milliseconds: widget.fast ? 110 : 650), (_) => _step.value++);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(MovingBulbs old) {
    super.didUpdateWidget(old);
    if (old.fast != widget.fast) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(14)),
          child: CustomPaint(painter: _Bulbs(_step), child: widget.child),
        ),
      );
}

class _Bulbs extends CustomPainter {
  _Bulbs(this.step) : super(repaint: step);
  final ValueNotifier<int> step;
  @override
  void paint(Canvas c, Size s) {
    const edge = 10.5, r = 3.7;
    final across = max(2, ((s.width - edge * 2) / 28).round()), down = max(2, ((s.height - edge * 2) / 28).round());
    final w = (s.width - edge * 2) / across, h = (s.height - edge * 2) / down;
    // Around the frame in one line, so the light seems to walk.
    final spots = [
      for (var i = 0; i < across; i++) Offset(edge + i * w, edge),
      for (var i = 0; i < down; i++) Offset(s.width - edge, edge + i * h),
      for (var i = across; i > 0; i--) Offset(edge + i * w, s.height - edge),
      for (var i = down; i > 0; i--) Offset(edge, edge + i * h),
    ];
    final glow = Paint()..color = _gold.withValues(alpha: .25), on = Paint()..color = _lamp, off = Paint()..color = const Color(0xFFE0A070);
    for (final (i, p) in spots.indexed) {
      if ((i + step.value) % 3 == 0) {
        c.drawCircle(p, r, off);
      } else {
        c
          ..drawCircle(p, r * 1.9, glow)
          ..drawCircle(p, r, on);
      }
    }
  }

  @override
  bool shouldRepaint(_Bulbs old) => false;
}
