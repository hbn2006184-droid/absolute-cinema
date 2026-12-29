import 'dart:async';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/street.dart';
import '../state/tips.dart';
import 'first_run.dart' show Avatar;
import 'logo.dart' show Loading;
import 'open.dart';
import 'phone.dart';
import 'street_page.dart' show showFriends;
import 'widgets.dart';

/// Room under a poster for who sent it and his words.
double tipHeight(BuildContext context) => posterWidth(context) * 1.5 + (Phone.of(context) ? 76 : 88);

/// One title a friend told about. Once it is watched it asks how it was.
class TipCard extends StatelessWidget {
  const TipCard(this.tip, {super.key});
  final Tip tip;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), t = s.tips.titleOf(tip), phone = Phone.of(context);
    final w = posterWidth(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: w * 1.5,
        child: Stack(fit: StackFit.expand, children: [
          PosterCard(t, dim: !t.available, onTap: () => openTitle(context, t)),
          if (!t.available)
            Align(
                alignment: Alignment.bottomCenter,
                child: IgnorePointer(child: Padding(padding: const EdgeInsets.only(bottom: 9), child: Tag.text('مو باشتراكك')))),
        ]),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Avatar(tip.from.avatar, size: phone ? 24 : 28),
        const SizedBox(width: 8),
        Expanded(
            child: Text(tip.from.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 13 : 14.5, fontWeight: FontWeight.w700))),
        SizedBox(
            width: 32,
            height: 32,
            child: IconButton(
                padding: EdgeInsets.zero,
                tooltip: 'شيله من هنا',
                onPressed: () => s.tips.drop(tip),
                icon: const Icon(Icons.close_rounded, size: 18, color: C.muted))),
      ]),
      const SizedBox(height: 2),
      if (tip.seen)
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(children: [
              const Text('شلون جان؟ ', style: TextStyle(fontSize: 13, color: C.muted)),
              for (var i = 1; i <= 5; i++)
                InkResponse(
                    radius: 18,
                    onTap: () => s.tips.rate(tip, i),
                    child: Tooltip(
                        message: '$i من 5',
                        child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 1, vertical: 4),
                            child: Icon(Icons.star_outline_rounded, size: 23, color: Color(0xFFF2C230))))),
            ]))
      else if (tip.words.isNotEmpty)
        Text(tip.words,
            maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 12 : 13.5, height: 1.45, color: const Color(0xFFC9C5C1))),
    ]);
  }
}

/// Opens the way to tell friends about a title.
void showTip(BuildContext context, Title t, {String poster = '', int? tmdbId}) {
  final s = AppScope.read(context);
  final about = Title(
      kind: t.kind, id: t.id, key: t.key, name: t.name, rawName: t.rawName, poster: t.poster, year: t.year, tmdbId: tmdbId ?? t.tmdbId);
  unawaited(showDialog<void>(
      context: context, builder: (_) => AppScope(state: s, child: TipDialog(title: about, poster: poster.isEmpty ? t.poster : poster))));
}

class TipDialog extends StatefulWidget {
  const TipDialog({super.key, required this.title, required this.poster});
  final Title title;
  final String poster;
  @override
  State<TipDialog> createState() => _TipDialogState();
}

class _TipDialogState extends State<TipDialog> {
  final _words = TextEditingController();
  final _to = <String>{};
  bool _busy = false, _sent = false;
  String? _wrong;

  @override
  void initState() {
    super.initState();
    final street = AppScope.read(context).street;
    if (!Street.posed) unawaited(street.look());
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || _to.isEmpty) return;
    setState(() => _busy = true);
    final wrong = await AppScope.read(context).tips.send(widget.title, widget.poster, _to, _words.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _wrong = wrong;
      _sent = wrong == null;
    });
    if (wrong != null) return;
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (mounted) unawaited(Navigator.of(context).maybePop());
  }

  Widget _friend(Neighbour n) {
    final on = _to.contains(n.id);
    return Semantics(
      selected: on,
      child: Material(
        color: on ? C.red : C.raised,
        borderRadius: BorderRadius.circular(26),
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: () => setState(() => on ? _to.remove(n.id) : _to.add(n.id)),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 16, 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Avatar(n.avatar, size: 38),
              const SizedBox(width: 10),
              ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15))),
              if (on) ...[const SizedBox(width: 6), const Icon(Icons.check_rounded, size: 19)],
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), friends = s.street.friends;
    final Widget body;
    if (!s.street.can) {
      body = const Text('ادخل لحسابك من الإعدادات أول، حتى توصل ترشيحاتك لأصدقائك.', style: TextStyle(height: 1.7));
    } else if (friends == null) {
      body = Center(child: Padding(padding: const EdgeInsets.all(20), child: s.street.problem == null ? const Loading(width: 56) : Text(s.street.problem!.message)));
    } else if (friends.isEmpty) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('ما عندك أصدقاء بالشارع بعد. ضيف واحد بكوده، وبعدها ترشحله.', style: TextStyle(height: 1.7)),
        const SizedBox(height: 16),
        Btn('ضيف صديق', () {
          Navigator.of(context).pop();
          showFriends(context);
        }, icon: Icons.person_add_alt_1_rounded),
      ]);
    } else if (_sent) {
      body = const Row(children: [
        Icon(Icons.check_circle_rounded, color: C.bright, size: 28),
        SizedBox(width: 12),
        Expanded(child: Text('وصل الترشيح', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
      ]);
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 10, children: [for (final n in friends) _friend(n)]),
        const SizedBox(height: 18),
        TextField(
          controller: _words,
          maxLines: 2,
          minLines: 1,
          inputFormatters: [LengthLimitingTextInputFormatter(120)],
          decoration: const InputDecoration(hintText: 'كلمة وياه، إذا تحب'),
        ),
        if (_wrong != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_wrong!, style: const TextStyle(color: C.redText))),
        const SizedBox(height: 18),
        Align(
            alignment: AlignmentDirectional.centerStart,
            child: Btn(_busy ? 'ديوصل' : 'دزه', _busy || _to.isEmpty ? null : () => unawaited(_send()), icon: Icons.send_rounded)),
      ]);
    }
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              SizedBox(width: 58, height: 87, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Art(widget.poster, label: widget.title.name))),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('رشّحه لصديق', style: TextStyle(color: C.muted, fontSize: 15)),
                const SizedBox(height: 4),
                Text(widget.title.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.4)),
              ])),
            ]),
            const SizedBox(height: 20),
            body,
          ]),
        ),
      ),
    );
  }
}
