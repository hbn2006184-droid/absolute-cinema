import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import '../sync/pretend.dart';
import 'account_page.dart';
import 'cinema_front.dart';
import 'first_run.dart' show Avatar;
import 'hall.dart';
import 'logo.dart';
import 'open.dart';
import 'phone.dart';
import 'widgets.dart';

/// Every friend has a cinema here. Whoever watches a film has his lights on, and his friends can walk in.
class StreetPage extends StatefulWidget {
  const StreetPage({super.key});
  @override
  State<StreetPage> createState() => _StreetPageState();
}

class _StreetPageState extends State<StreetPage> {
  late final Street _s = AppScope.read(context).street;
  final _walk = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _s.can && !Street.posed) _s.watch();
    });
  }

  @override
  void dispose() {
    _s.unwatch();
    _walk.dispose();
    super.dispose();
  }

  Widget _bare(String title, String note, List<Widget> then) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(note, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 16, height: 1.7)),
            const SizedBox(height: 22),
            ...then,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), phone = Phone.of(context);
    final all = _s.friends;
    if (!_s.can) {
      return _bare('شارعك إنت وأصدقائك', 'ادخل بحسابك أول، حتى نعرف منو أصدقائك', [
        Btn('ادخل بحسابك', () => unawaited(push(context, const AccountPage()))),
      ]);
    }
    if (all == null) {
      return _s.problem == null
          ? const Center(child: Loading())
          : _bare('ما كدرنا نوصل للشارع', _s.problem!.message, [Btn('جرب مرة ثانية', () => unawaited(_s.look()))]);
    }
    final lit = [for (final n in all) if (n.show != null) n], dark = [for (final n in all) if (n.show == null) n];
    final me = Viewer(id: app.cloud.email, name: app.profileName.isEmpty ? 'مالتك' : app.profileName, avatar: app.avatar);
    return LayoutBuilder(builder: (context, box) {
      final under = phone ? tabsOf(context) + 96 : 150.0;
      final ground = box.maxHeight - under, room = ground - (phone ? topOf(context) + 118 : 150);
      final tall = min(room, phone ? 560.0 : 640.0);
      final wide = phone ? min(box.maxWidth * .8, tall * .72) : min(tall * .68, 420.0);
      Widget lot(double width, double height, Widget front, List<Widget> below) => SizedBox(
            width: width,
            height: box.maxHeight,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(bottom: phone ? tabsOf(context) - 60 : 0, child: front),
              Positioned(
                  top: ground + (phone ? 18 : 40),
                  left: -10,
                  right: -10,
                  child: Column(mainAxisSize: MainAxisSize.min, children: below)),
            ]),
          );
      final mineTall = phone && all.isEmpty ? .5 : .7;
      Widget note(String t) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xFFD9D5D0))));

      final invite = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('شارعك فارغ', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('ضيف صديقك، وتطلع سينمته هنا. من يشغل فلم تضوي، وتدخل تشوف وياه.', style: TextStyle(color: Color(0xFFC9C5C1), fontSize: 16, height: 1.7)),
        const SizedBox(height: 16),
        Btn('ضيف صديق', () => showFriends(context), icon: Icons.person_add_alt_1_rounded),
        const SizedBox(height: 8),
        const TryAlone(),
      ]);
      final fronts = [
        for (final n in lit)
          lot(
              wide,
              tall,
              CinemaFront(
                  width: wide,
                  ground: ground,
                  height: tall,
                  of: n,
                  lit: true,
                  words: n.show!.about.name,
                  small: _where(n.show!),
                  poster: posterOf(app, n.show!.about),
                  inside: [n, ...n.seats]),
              [
                Btn(n.seats.isEmpty ? 'ادخل وياه' : 'ادخل وياهم', () => unawaited(enterHall(context, n))),
                note(n.id == Pretend.id ? 'صديق تجريبي، مو حقيقي' : _inside(n)),
              ]),
        lot(
            wide * .72,
            tall * mineTall,
            CinemaFront(width: wide * .72, ground: ground, height: tall * mineTall, of: me, words: _s.open ? 'سينمتك' : 'بابك مسدود'),
            [note(_s.open ? 'تضوي من تشغل فلم' : 'محد يشوف شنو تشغل')]),
        for (final n in dark)
          lot(wide * .66, tall * .62, CinemaFront(width: wide * .66, ground: ground, height: tall * .62, of: n, words: 'مسدودة'),
              [note(n.last.isEmpty ? 'بعده ما عرض شي' : 'آخر عرض: ${n.last}')]),
        if (all.isEmpty && !phone) SizedBox(width: 400, height: ground, child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [invite, const SizedBox(height: 40)])),
      ];
      return Stack(children: [
        Positioned.fill(child: NightSky(ground: ground)),
        Positioned.fill(
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent && _walk.hasClients) {
                final by = e.scrollDelta.dy.abs() > e.scrollDelta.dx.abs() ? e.scrollDelta.dy : -e.scrollDelta.dx;
                _walk.jumpTo((_walk.offset + by).clamp(0.0, _walk.position.maxScrollExtent));
              }
            },
            child: SingleChildScrollView(
              controller: _walk,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: box.maxWidth),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: phone ? box.maxWidth * .1 : 56),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, f) in fronts.indexed) ...[if (i > 0) SizedBox(width: phone ? 22 : 34), f],
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (phone && all.isEmpty) Positioned(top: topOf(context) + 140, left: padOf(context), right: padOf(context), child: invite),
        if (!phone) Positioned(left: 0, right: 0, top: ground + 24, child: Container(height: 4, color: const Color(0xFF24242A))),
        PositionedDirectional(
          top: phone ? topOf(context) + 66 : 96,
          start: padOf(context),
          child: Row(children: [
            _Pill(Icons.group_rounded, all.isEmpty ? 'أصدقائي' : 'أصدقائي ${all.length}', () => showFriends(context)),
            const SizedBox(width: 10),
            _Pill(_s.open ? Icons.meeting_room_rounded : Icons.door_front_door_rounded, _s.open ? 'بابك مفتوح' : 'بابك مسدود',
                () => unawaited(_s.door(!_s.open)),
                on: !_s.open),
          ]),
        ),
      ]);
    });
  }

  String _where(Show s) {
    final a = s.about;
    if (a.kind == TitleKind.series) return 'الموسم ${a.season}، الحلقة ${a.episode}';
    final at = s.placeAt(_s.clock.now) ~/ 60, all = a.seconds ~/ 60;
    return all > 0 ? 'الدقيقة ${min(at, all)} من $all' : '';
  }
}

/// The poster from this device's own library, since the friend never says where his comes from.
String posterOf(AppState app, ShowAbout a) => (app.byKey(a.key) ?? app.inSource(a.wanted)).poster;

String _inside(Neighbour n) => switch (n.seats.length) {
      0 => '${n.name} بوحده بالصالة',
      1 => '${n.name} و${n.seats.first.name} جوّه',
      final k => '${n.name} و$k وياه جوّه',
    };

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.text, this.onTap, {this.on = false});
  final IconData icon;
  final String text;
  final VoidCallback onTap;
  final bool on;
  @override
  Widget build(BuildContext context) => Material(
        color: on ? C.red : const Color(0xFF232327),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 20),
              const SizedBox(width: 9),
              Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.4)),
            ]),
          ),
        ),
      );
}

void showFriends(BuildContext context) {
  final s = AppScope.read(context);
  unawaited(showDialog<void>(context: context, builder: (_) => AppScope(state: s, child: const FriendsDialog())));
}

/// The viewer's own code, a place for a friend's, and who is on the street already.
class FriendsDialog extends StatefulWidget {
  const FriendsDialog({super.key});
  @override
  State<FriendsDialog> createState() => _FriendsDialogState();
}

class _FriendsDialogState extends State<FriendsDialog> {
  final _code = TextEditingController();
  bool _busy = false, _copied = false;
  String? _said, _asking;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy || _code.text.trim().isEmpty) return;
    setState(() => _busy = true);
    final wrong = await AppScope.read(context).street.add(_code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = wrong;
      if (wrong == null) _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).street, c = s.code;
    final shown = c.length == 8 ? '${c.substring(0, 4)}-${c.substring(4)}' : c;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const Text('أصدقائي', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            const Text('كودك، دزه لصديقك:', style: TextStyle(color: C.muted, fontSize: 15)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 8, 8),
              decoration: BoxDecoration(color: C.raised, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(shown.isEmpty ? '...' : shown,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w700, letterSpacing: 2)),
                  ),
                ),
                TextButton.icon(
                    onPressed: c.isEmpty
                        ? null
                        : () {
                            unawaited(Clipboard.setData(ClipboardData(text: shown)));
                            setState(() => _copied = true);
                          },
                    icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 19),
                    label: Text(_copied ? 'تمام' : 'انسخه')),
              ]),
            ),
            const SizedBox(height: 20),
            const Text('عندك كود صديقك؟', style: TextStyle(color: C.muted, fontSize: 15)),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  inputFormatters: [LengthLimitingTextInputFormatter(12)],
                  style: const TextStyle(fontSize: 19, letterSpacing: 1.5),
                  decoration: InputDecoration(hintText: 'ABCD-2345', errorText: _said, errorMaxLines: 3),
                  onSubmitted: (_) => unawaited(_add()),
                ),
              ),
              const SizedBox(width: 10),
              Btn('ضيفه', _busy ? null : () => unawaited(_add()), height: 52),
            ]),
            const SizedBox(height: 10),
            const Text('من تضيفه، كل واحد بيكم يشوف شنو يشغل الثاني ويكدر يدخل وياه.',
                style: TextStyle(color: C.muted, fontSize: 13.5, height: 1.6)),
            for (final n in s.friends ?? const <Neighbour>[])
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(children: [
                  Avatar(n.avatar, size: 42),
                  const SizedBox(width: 12),
                  Expanded(child: Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                  if (_asking == n.id) ...[
                    TextButton(onPressed: () => setState(() => _asking = null), child: const Text('لا')),
                    Btn('شيله', () => unawaited(s.drop(n.id)), tone: Tone.danger, height: 42),
                  ] else
                    IconButton(
                        tooltip: 'شيله من الشارع',
                        onPressed: () => setState(() => _asking = n.id),
                        icon: const Icon(Icons.person_remove_alt_1_rounded, color: C.muted, size: 21)),
                ]),
              ),
            const SizedBox(height: 14),
            const TryAlone(),
          ]),
        ),
      ),
    );
  }
}

/// Brings a made-up friend to the street, or sends him away.
class TryAlone extends StatelessWidget {
  const TryAlone({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).street;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: s.pretending
            ? null
            : () async {
                final on = s.pretend == null, ok = await s.tryAlone(on);
                if (!context.mounted || !on) return;
                final said = ScaffoldMessenger.of(context);
                // Out of the way of the street, when this was pressed in the list of friends.
                if (ModalRoute.of(context) is PopupRoute) Navigator.of(context).pop();
                said.showSnackBar(SnackBar(duration: const Duration(seconds: 7), content: Text(ok ? 'سالم فتح سينمته بشارعك. ادخل وياه، أو شغّل فلم وهو يدخل عليك' : 'ما كدرنا نشغّل فلم من اشتراكك هسه، جرب بعد شوية')));
              },
        icon: s.pretending
            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
            : Icon(s.pretend == null ? Icons.smart_toy_outlined : Icons.close_rounded, size: 20),
        label: Text(s.pretending
            ? 'سالم ديختار فلم من اشتراكك'
            : s.pretend == null
                ? 'جرب بوحدك ويا صديق تجريبي'
                : 'طلّع الصديق التجريبي'),
      ),
    );
  }
}
