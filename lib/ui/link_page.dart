import 'dart:async';
import 'dart:io';

import 'package:cinema_phone/cinema_phone.dart';
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../core/theme.dart';
import '../data/account_client.dart';
import '../state/account.dart';
import '../state/app_state.dart';
import 'account_page.dart';
import 'logo.dart';
import 'open.dart' show push;
import 'phone.dart';
import 'widgets.dart';

/// Which side of a square code this device can be on.
abstract final class Linking {
  /// Set by tests, which run on a computer: 'shows', 'scans' or nothing.
  static String? pretend;
  static bool get shows => pretend == null ? Platform.isWindows : pretend == 'shows';
  static bool get scans => pretend == null ? CinemaPhone.here : pretend == 'scans';
  static bool get any => shows || scans;
}

/// Signs in by a square code, from the first pages.
class LinkButton extends StatelessWidget {
  const LinkButton({super.key});
  @override
  Widget build(BuildContext context) => Linking.shows
      ? Btn('ادخل بالباركود من تلفونك', () => unawaited(push(context, const LinkPage())),
          icon: Icons.qr_code_2_rounded, tone: Tone.quiet, height: 52, wide: true)
      : Btn('امسح باركود من الحاسبة', () => unawaited(scanLink(context)),
          icon: Icons.qr_code_scanner_rounded, tone: Tone.quiet, height: 52, wide: true);
}

/// Opens the camera, then does what the scanned code is for.
Future<void> scanLink(BuildContext context) async {
  final cloud = AppScope.read(context).cloud;
  final text = await CinemaPhone.scan(cloud.signedIn ? 'صوّر الباركود الطالع بالحاسبة' : 'من الحاسبة: الإعدادات، الحساب، دخّل تلفونك');
  if (text == null || !context.mounted) return;
  await openLink(context, text);
}

Future<void> openLink(BuildContext context, String text) async {
  final cloud = AppScope.read(context).cloud;
  final code = LinkCode.read(text);
  if (code == null) return say(context, 'هذا مو باركود مال Absolute Cinema');
  if (code.invites) {
    if (cloud.signedIn) return say(context, 'هذا التلفون داخل بحسابك من قبل');
    return push(context, LinkPage(scanned: code));
  }
  if (!cloud.signedIn) {
    return say(context, 'لازم هذا التلفون يكون داخل بحسابه أول. إذا حسابك مفتوح بالحاسبة، صوّر الباركود من إعداداتها');
  }
  try {
    final guest = await cloud.linkInfo(code.id);
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('تدخّل \u2068${guest.name}\u2069 على حسابك؟'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('وافق بس إذا نفس هذا الرقم طالع بالحاسبة كدامك', style: TextStyle(height: 1.7)),
          const SizedBox(height: 14),
          MatchNumber(guest.number),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('لا')),
          Btn('موافق', () => Navigator.pop(d, true), height: 44),
        ],
      ),
    );
    await cloud.linkAnswer(guest, yes: yes ?? false);
    if (context.mounted && yes == true) say(context, 'تمام، الحاسبة دا تدخل على حسابك');
  } on AccountException catch (e) {
    if (context.mounted) say(context, e.problem.message);
  }
}

/// The two digits both screens show.
class MatchNumber extends StatelessWidget {
  const MatchNumber(this.number, {super.key});
  final String number;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'الرقم $number',
        excludeSemantics: true,
        child: Text(number,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 48, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: 6)),
      );
}

/// A square code, dark on white so every camera reads it.
class QrPicture extends StatelessWidget {
  const QrPicture(this.text, {super.key, this.size = 260});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'باركود للتصوير',
        image: true,
        child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: CustomPaint(painter: _QrPainter(text))),
      );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.text) : _code = QrImage(QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
  final String text;
  final QrImage _code;
  @override
  void paint(Canvas canvas, Size size) {
    // Whole pixels, with the four empty squares every code needs around it.
    final n = _code.moduleCount;
    final cell = (size.width / (n + 8)).floorToDouble();
    final at = (size.width - cell * n) / 2;
    final ink = Paint()
      ..color = C.bg
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_code.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(at + x * cell, at + y * cell, cell, cell), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}

/// Shows a code and waits, on either side:
/// a signed-out computer asking to enter, a signed-in one inviting a phone, or a phone that scanned an invitation.
class LinkPage extends StatefulWidget {
  const LinkPage({super.key, this.invite = false, this.scanned, this.posed});
  final bool invite;
  final LinkCode? scanned;

  /// What a drawn picture shows, without a server.
  final (LinkCode, LinkGuest?)? posed;
  @override
  State<LinkPage> createState() => _LinkPageState();
}

class _LinkPageState extends State<LinkPage> {
  LinkCode? _code;
  LinkGuest? _guest;
  String? _error;
  bool _busy = false, _stopped = false;
  int _made = 0;
  Timer? _timer;

  Account get _cloud => AppScope.read(context).cloud;

  @override
  void initState() {
    super.initState();
    if (widget.posed case (final code, final guest)?) {
      _code = code;
      _guest = guest;
      return;
    }
    unawaited(_make());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _make() async {
    _timer?.cancel();
    setState(() {
      _code = null;
      _guest = null;
      _error = null;
      _stopped = false;
    });
    try {
      final scanned = widget.scanned;
      final code = scanned != null
          ? await _cloud.linkJoin(scanned)
          : widget.invite
              ? await _cloud.linkInvite()
              : await _cloud.linkAsk();
      if (!mounted) return;
      _made++;
      setState(() => _code = code);
      _next();
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.problem.message);
    }
  }

  void _next() {
    if (mounted) _timer = Timer(const Duration(seconds: 2), () => unawaited(_look()));
  }

  Future<void> _look() async {
    final code = _code;
    if (code == null || _busy) return;
    final LinkState state;
    LinkGuest? guest;
    try {
      if (widget.invite) {
        (state, guest) = await _cloud.linkLook(code);
      } else {
        state = await _cloud.linkClaim(code);
      }
    } on AccountException catch (e) {
      if (!mounted) return;
      if (e.problem == AccountProblem.offline || e.problem == AccountProblem.tooSoon) return _next();
      return setState(() => _error = e.problem.message);
    }
    if (!mounted) return;
    switch (state) {
      case LinkState.approved:
        widget.invite ? Navigator.of(context).pop() : _in();
      case LinkState.denied:
        setState(() => _error = 'ما انقبل الدخول من الجهاز الثاني');
      case LinkState.over:
        // A fresh code takes its place, but not forever on a screen left open.
        if (widget.scanned != null) {
          setState(() => _error = AccountProblem.linkOver.message);
        } else if (_made < 5) {
          unawaited(_make());
        } else {
          setState(() => _stopped = true);
        }
      case LinkState.offered || LinkState.pending:
        if (guest?.name != _guest?.name) setState(() => _guest = guest);
        _next();
    }
  }

  /// Signed in: on to the question about the subscription, or the app.
  void _in() {
    final s = AppScope.read(context);
    final ask = s.cloud.shouldAsk(s.client?.login);
    final nav = Navigator.of(context)..popUntil((r) => r.isFirst);
    if (ask) unawaited(push(nav.context, const AccountPage(step: AccountStep.subscription)));
  }

  Future<void> _answer(bool yes) async {
    final g = _guest;
    if (g == null || _busy) return;
    setState(() => _busy = true);
    _timer?.cancel();
    try {
      await _cloud.linkAnswer(g, yes: yes);
      if (!mounted) return;
      say(context, yes ? 'تمام، \u2068${g.name}\u2069 دا يدخل على حسابك' : 'انرفض الدخول');
      Navigator.of(context).pop();
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _guest = null;
          _error = e.problem.message;
        });
      }
    }
  }

  Widget _head(String title, String note) => Column(children: [
        Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: Phone.of(context) ? 26 : 32, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(note, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 16, height: 1.7)),
        const SizedBox(height: 26),
      ]);

  List<Widget> _content() {
    if (_error case final e?) {
      final again = widget.scanned == null;
      return [
        _head('ما اكتمل الدخول', e),
        Btn(again ? 'باركود جديد' : 'رجوع', again ? () => unawaited(_make()) : () => Navigator.of(context).pop(), height: 56, wide: true),
      ];
    }
    if (_stopped) {
      return [
        _head('خلص وقت الباركود', 'طلّع واحد جديد من تكون جاهز تصوره'),
        Btn('باركود جديد', () {
          _made = 0;
          unawaited(_make());
        }, height: 56, wide: true),
      ];
    }
    if (_guest case final g?) {
      return [
        _head('\u2068${g.name}\u2069 يريد يدخل لحسابك', 'وافق بس إذا نفس هذا الرقم طالع بتلفونك'),
        Center(child: MatchNumber(g.number)),
        const SizedBox(height: 26),
        Btn('موافق', _busy ? null : () => unawaited(_answer(true)), height: 56, wide: true),
        const SizedBox(height: 12),
        Btn('لا', _busy ? null : () => unawaited(_answer(false)), tone: Tone.quiet, height: 56, wide: true),
      ];
    }
    final code = _code;
    if (widget.scanned != null) {
      return [
        _head('وافق من الحاسبة', 'لازم يطلع بيها نفس هذا الرقم'),
        SizedBox(height: 64, child: Center(child: code == null ? const Loading(width: 44) : MatchNumber(code.number))),
        const SizedBox(height: 20),
        if (code != null) const Center(child: Loading(width: 36)),
      ];
    }
    return [
      widget.invite
          ? _head('دخّل تلفونك', 'افتح التطبيق بتلفون الأندرويد، واضغط "امسح باركود من الحاسبة"')
          : _head('ادخل من تلفونك', 'من تطبيق الأندرويد: الإعدادات، الحساب، "امسح باركود"'),
      Center(child: code == null ? const SizedBox(width: 260, height: 260, child: Center(child: Loading())) : QrPicture(code.text)),
      const SizedBox(height: 22),
      if (code != null && !widget.invite) ...[
        const Text('لازم يطلع بتلفونك نفس هذا الرقم', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 15)),
        Center(child: MatchNumber(code.number)),
      ] else
        const Text('بعد ما تصوره، نسألك هنا قبل ما يدخل', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 15)),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Stack(children: [
          Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  28, 28 + topOf(context) + (Phone.of(context) ? 24 : 0), 28, 28 + MediaQuery.paddingOf(context).bottom),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Center(child: Logo(width: 72)),
                  const SizedBox(height: 22),
                  ..._content(),
                ]),
              ),
            ),
          ),
          PositionedDirectional(
              top: Phone.of(context) ? topOf(context) + 6 : 22,
              start: Phone.of(context) ? 12 : 26,
              child: RoundButton(Icons.arrow_back, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), color: C.raised)),
        ]),
      );
}
