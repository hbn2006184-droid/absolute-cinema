import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/app_state.dart';
import 'account_page.dart';
import 'link_page.dart';
import 'logo.dart';
import 'motion.dart';
import 'notice.dart';
import 'open.dart' show push;
import 'phone.dart';
import 'widgets.dart';

/// The viewer's chosen picture, round.
class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 46, this.ring});
  final String name;
  final double size;
  final Color? ring;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            shape: BoxShape.circle, border: ring == null ? null : Border.all(color: ring!, width: size > 90 ? 4 : 2)),
        padding: EdgeInsets.all(ring == null ? 0 : (size > 90 ? 4 : 2)),
        child: ClipOval(child: Image.asset('assets/avatars/$name.png', fit: BoxFit.cover)),
      );
}

/// Dark, with a red light from one corner: the ground of the first pages.
class _Lit extends StatelessWidget {
  const _Lit({required this.child, this.step, this.onBack});
  final Widget child;
  final int? step;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
              gradient: RadialGradient(
                  center: Alignment(.75, -.85), radius: 1.15, colors: [Color(0xFF5A0A11), Color(0xFF22070A), C.bg], stops: [0, .5, 1])),
          child: Stack(children: [
            Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(26, topOf(context) + 64, 26, 28 + MediaQuery.paddingOf(context).bottom),
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: child),
              ),
            ),
            if (step case final n?)
              Positioned(top: topOf(context) + 26, left: 0, right: 0, child: StepDots(at: n)),
            if (UpdateNotice.due(AppScope.of(context))) const UpdateNotice(),
            if (onBack != null)
              PositionedDirectional(
                  top: topOf(context) + 10,
                  start: Phone.of(context) ? 12 : 26,
                  child: RoundButton(Icons.arrow_back, 'رجوع', onBack, color: C.raised)),
          ]),
        ),
      );
}

/// How far the first steps have come.
class StepDots extends StatelessWidget {
  const StepDots({super.key, required this.at});
  final int at;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'الخطوة $at من 3',
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 1; i <= 3; i++)
            Container(
              width: 24,
              height: 4,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                  color: i <= at ? C.bright : const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(2)),
            ),
        ]),
      );
}

/// The very first page.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  Widget _point(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Icon(icon, color: C.redText, size: 22),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.5))),
        ]),
      );

  @override
  Widget build(BuildContext context) => _Lit(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Center(child: Logo(width: 116)),
          const SizedBox(height: 22),
          const Text(appName,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
          const SizedBox(height: 34),
          _point(Icons.play_circle_outline_rounded, 'توقف بجهاز وتكمل من نفس المكان بالثاني'),
          _point(Icons.bookmark_outline_rounded, 'قائمتك ومفضلتك وعلامات "شفته" وياك وين ما تدخل'),
          _point(Icons.lock_outline_rounded, 'بإيميلك وكود يوصلك، بدون كلمة سر'),
          const SizedBox(height: 32),
          Btn('ادخل بإيميلك', () => unawaited(push(context, const AccountPage())), height: 56, wide: true),
          const SizedBox(height: 10),
          if (Linking.any) ...[const LinkButton(), const SizedBox(height: 10)],
          Btn('كمّل بدون حساب', AppScope.read(context).welcome, tone: Tone.quiet, height: 52, wide: true),
          const SizedBox(height: 14),
          const Text('تكدر تسوي الحساب بعدين من الإعدادات',
              textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 14)),
        ]),
      );
}

/// A name and a picture, the first time or from the settings.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.edit = false});
  final bool edit;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final _name = TextEditingController(text: AppScope.read(context).profileName);
  late String _avatar = AppScope.read(context).avatar;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty) return;
    AppScope.read(context).setProfile(_name.text, _avatar);
    if (widget.edit) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => _Lit(
        // Someone who used the app before is not on the first steps.
        step: widget.edit || AppScope.of(context).client != null ? null : 1,
        onBack: widget.edit ? () => Navigator.of(context).pop() : null,
        child: Column(children: [
          AnimatedSwitcher(
              duration: motion(context, 200),
              child: Avatar(_avatar, key: ValueKey(_avatar), size: 132, ring: Colors.white)),
          const SizedBox(height: 20),
          Text(widget.edit ? 'اسمك وصورتك' : 'شنو اسمك؟',
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
          const SizedBox(height: 22),
          TextField(
            controller: _name,
            maxLength: 24,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
                hintText: 'الاسم اللي يطلع بالبرنامج',
                counterText: '',
                contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 18)),
          ),
          const SizedBox(height: 24),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
            for (final a in AppState.avatars)
              Semantics(
                button: true,
                selected: a == _avatar,
                label: 'صورة ${AppState.avatars.indexOf(a) + 1}',
                child: Lift(
                  radius: 40,
                  scale: 1.08,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _avatar = a),
                    child: Avatar(a, size: 58, ring: a == _avatar ? Colors.white : Colors.transparent),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 28),
          Btn(widget.edit ? 'احفظ' : 'التالي', _name.text.trim().isEmpty ? null : _save, height: 56, wide: true),
          if (!widget.edit) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: AppScope.read(context).profileLater, child: const Text('بعدين')),
          ],
        ]),
      );
}

/// What the new subscription holds, counted up while it arrives.
class ReadyPage extends StatelessWidget {
  const ReadyPage({super.key});

  static String _grouped(int n) =>
      '$n'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

  Widget _count(IconData icon, String name, int count, {required bool done, required bool now}) => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
            color: const Color(0x99141416),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: now ? const Color(0x66D3303B) : const Color(0x1FFFFFFF))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 24, color: now ? C.redText : C.muted),
          const SizedBox(height: 12),
          if (done)
            Text(_grouped(count), style: const TextStyle(fontSize: 26, height: 1.2, fontWeight: FontWeight.w700))
          else
            SizedBox(
                height: 31,
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: now ? const Loading(width: 24) : const Text('...', style: TextStyle(color: C.muted)))),
          const SizedBox(height: 4),
          Text(name, style: const TextStyle(color: C.muted, fontSize: 14)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final name = s.profileName;
    final ends = s.account?.expires;
    final empty = !s.refreshing && s.groups.isEmpty && s.movies.titles.isEmpty && s.series.titles.isEmpty;
    final done = !s.firstLoad;
    bool ready(int part) => done || s.partsDone > part;
    bool now(int part) => !done && s.partsDone == part;
    return _Lit(
      step: 3,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Avatar(s.avatar, size: 132, ring: C.bright)),
        const SizedBox(height: 20),
        Text(
            empty
                ? 'ما كدرنا نجيب المحتوى'
                : done
                    ? (name.isEmpty ? 'كلشي جاهز' : 'هلا بيك يا $name')
                    : 'دا نجهز مكتبتك',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
            empty
                ? s.refreshError ?? 'الاشتراك يرد بس ما بيه محتوى'
                : ends != null
                    ? 'اشتراكك فعال لحد ${ends.day}/${ends.month}/${ends.year}'
                    : done
                        ? 'هذا اللي لكيناه باشتراكك'
                        : 'أول مرة بس، وبعدها يفتح بسرعة',
            textAlign: TextAlign.center,
            style: const TextStyle(color: C.muted, fontSize: 15, height: 1.6)),
        const SizedBox(height: 28),
        if (!empty) ...[
          Row(children: [
            Expanded(
                child: _count(Icons.movie_rounded, 'أفلام', s.movies.titles.length, done: ready(1), now: now(1))),
            const SizedBox(width: 12),
            Expanded(
                child:
                    _count(Icons.video_library_rounded, 'مسلسلات', s.series.titles.length, done: ready(2), now: now(2))),
          ]),
          const SizedBox(height: 12),
          _count(Icons.sensors_rounded, 'قنوات', s.groups.length, done: ready(0), now: now(0)),
          const SizedBox(height: 28),
        ],
        if (empty) Btn('جرب مرة ثانية', () => unawaited(s.refresh()), height: 56, wide: true),
        if (empty) const SizedBox(height: 10),
        Btn(empty ? 'كمّل للبرنامج' : (done ? 'يلا نبدي' : 'لحظة ويجهز'), done ? s.goIn : null,
            tone: empty ? Tone.quiet : Tone.red, height: 56, wide: true),
      ]),
    );
  }
}
