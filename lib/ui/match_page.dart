import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/matches_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/matches.dart';
import 'league_page.dart';
import 'match_bits.dart';
import 'open.dart';
import 'phone.dart';
import 'player_page.dart';
import 'ticket.dart';
import 'widgets.dart';
import 'window.dart';

void openMatch(BuildContext context, Game g) => unawaited(push(context, EscapeOut(child: MatchPage(game: g))));

/// Tears the ticket and goes in. With motion turned off it goes straight in.
Future<void> enterMatch(BuildContext context, Game g, List<Hall> halls, int at, {ChannelVariant? quality}) async {
  final s = AppScope.read(context);
  final groups = [for (final h in halls) h.group];
  if (quality != null) s.store.setPreferred(s.source, groups[at].key, quality.channel.id);
  if (MediaQuery.disableAnimationsOf(context)) return openChannel(context, groups, at);
  final navigator = Navigator.of(context);
  final curtain = Curtain();
  final hidden = s.matches.hidden;
  final now = Matches.now;
  showTicket(context, curtain, (torn) => MatchTicket(g, halls[at].label, torn: torn, hidden: hidden, now: now), Arena(g));
  await Future<void>.delayed(const Duration(milliseconds: 350));
  if (!navigator.mounted) return;
  await navigator.push(stillRoute(PlayerPage(state: s, groups: groups, index: at, curtain: curtain)));
}

/// The stadium: the score between the lights, the halls to enter, and what happened so far.
class MatchPage extends StatefulWidget {
  const MatchPage({super.key, required this.game, this.events, this.flash});
  final Game game;

  /// Shown instead of real ones, for pictures of the page.
  final List<GameEvent>? events;
  final double? flash;
  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> with SingleTickerProviderStateMixin {
  late final Matches _m = AppScope.read(context).matches;
  late final _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400), value: widget.flash ?? 1);
  late Color _scorer = colorOf(widget.game.away);
  late Game _g = _m.find(widget.game.id) ?? widget.game;
  late List<GameEvent> _events = widget.events ?? const [];
  bool _shown = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _m.watch();
    if (widget.events == null && _g.sport == Sport.football) {
      unawaited(_ask());
      _timer = Timer.periodic(const Duration(seconds: 60), (_) {
        if (_g.isLive(Matches.now)) unawaited(_ask());
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppScope.of(context);
    final next = _m.find(widget.game.id);
    if (next == null || identical(next, _g)) return;
    final home = (next.hs ?? 0) > (_g.hs ?? 99), away = (next.as ?? 0) > (_g.as ?? 99);
    _g = next;
    // A goal: the lights take the colour of the team that scored.
    if ((home || away) && next.sport == Sport.football && !(_m.hidden && !_shown) && !MediaQuery.disableAnimationsOf(context)) {
      _scorer = colorOf(home ? next.home : next.away);
      unawaited(_flash.forward(from: 0));
      unawaited(_ask());
    }
  }

  Future<void> _ask() async {
    if (_g.at(Matches.now) == Stage.soon) return;
    final list = await _m.client.events(_g.id);
    if (list != null && mounted) setState(() => _events = list);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _m.unwatch();
    _flash.dispose();
    super.dispose();
  }

  bool get _hidden => _m.hidden && !_shown;

  void _bell() {
    final teams = [_g.home, _g.away];
    final all = teams.every(_m.teams.contains);
    for (final t in teams) {
      if (_m.teams.contains(t) == all) _m.toggle(t);
    }
    if (!all) {
      _m.answered();
      unawaited(AppScope.read(context).bells.forTeams());
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(all ? 'أُزيل الفريقان من فرقك' : 'سنذكّرك بمباريات ${_g.home.name} و${_g.away.name} قبل بدايتها بـ10 دقائق')));
  }

  Future<void> _wrong(String id) async {
    final chosen = await showDialog<ChannelGroup>(context: context, builder: (_) => ChannelPicker(id: id));
    if (chosen != null) _m.pick(id, chosen);
  }

  Widget _hall(List<Hall> halls, int i) {
    final h = halls[i];
    final phone = Phone.of(context);
    final byQuality = <Quality, ChannelVariant>{};
    for (final v in h.group.variants) {
      byQuality[v.quality] ??= v;
    }
    final s = AppScope.of(context);
    final fixed = s.store.preferred(s.source, h.group.key);
    final qualities = [
      for (final e in byQuality.entries)
        _Quality(e.key.label, on: fixed == null ? e.key == byQuality.keys.first : e.value.channel.id == fixed,
            onTap: () => unawaited(enterMatch(context, _g, halls, i, quality: e.value))),
    ];
    return Semantics(
      button: true,
      label: 'شاهد على ${h.label}',
      child: Material(
        color: C.panel,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16), side: BorderSide(color: i == 0 ? C.bright : C.panel, width: 2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(enterMatch(context, _g, halls, i)),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 22, vertical: phone ? 13 : 16),
            child: Row(children: [
              Expanded(
                flex: phone ? 2 : 1,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.label, style: TextStyle(fontSize: phone ? 19 : 22, fontWeight: FontWeight.w800, height: 1.4)),
                  Text(
                      h.id.startsWith('thmanyah') && !h.sure
                          ? 'لم يُعلن رقم القناة بعد'
                          : !h.sure
                              ? 'على الأغلب هنا'
                              : h.english ? 'تعليق إنجليزي' : 'تعليق عربي',
                      style: const TextStyle(color: Color(0xFFC9C5C1), fontSize: 14, height: 1.5)),
                ]),
              ),
              Flexible(flex: phone ? 3 : 1, child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: qualities)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _where(List<Hall> halls) {
    final phone = Phone.of(context);
    final title = TextStyle(fontSize: phone ? 21 : 24, fontWeight: FontWeight.w800, height: 1.4);
    final now = Matches.now;
    if (_g.at(now) == Stage.done || _g.at(now) == Stage.off) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(halls.isEmpty ? 'أين تُنقل المباراة' : 'اختر قاعتك', style: title),
      const SizedBox(height: 12),
      if (halls.isEmpty)
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
          child: Text(
              _g.channels.isEmpty
                  ? 'لا توجد قناة ناقلة معروفة لهذه المباراة حتى الآن.'
                  : 'تُنقل على ${_g.channels.map(hallName).join('، ')}، ولم نعثر عليها في اشتراكك.',
              style: const TextStyle(fontSize: 16, height: 1.8)),
        ),
      for (var i = 0; i < halls.length; i++) Padding(padding: const EdgeInsets.only(bottom: 12), child: _hall(halls, i)),
      if (_g.channels.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
              onPressed: () => unawaited(_wrong(halls.firstOrNull?.id ?? _g.channels.first)),
              child: Text(halls.isEmpty ? 'أعرف القناة، سأختارها' : 'ليست القناة الصحيحة؟ اختر غيرها')),
        ),
    ]);
  }

  Widget _story() {
    final phone = Phone.of(context);
    final list = _events.where((e) => e.kind != Happening.sub).toList().reversed.toList();
    if (_g.sport != Sport.football || _g.at(Matches.now) == Stage.soon || _hidden) return const SizedBox.shrink();
    Color color(GameEvent e) => switch (e.kind) {
          Happening.yellow => const Color(0xFFF4C542),
          Happening.red => const Color(0xFFE5333E),
          _ => colorOf(e.home ? _g.home : _g.away),
        };
    return Container(
      padding: EdgeInsets.fromLTRB(phone ? 16 : 22, 16, phone ? 16 : 22, 8),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('أحداث المباراة', style: TextStyle(fontSize: phone ? 19 : 22, fontWeight: FontWeight.w800, height: 1.4)),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('لا أحداث حتى الآن', style: TextStyle(color: C.muted))),
        for (final e in list)
          Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2A2A2F)))),
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Row(children: [
              SizedBox(width: 46, child: Text(e.minute, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              if (e.kind.scores)
                Icon(Icons.sports_soccer_rounded, size: 20, color: color(e))
              else
                Container(width: 13, height: 18, margin: const EdgeInsets.symmetric(horizontal: 3.5), decoration: BoxDecoration(color: color(e), borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.player.isEmpty ? e.kind.label : e.player, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16, height: 1.4)),
                  Text('${e.kind.label}، ${(e.home ? _g.home : _g.away).name}', style: const TextStyle(color: Color(0xFFB9B5B1), fontSize: 13.5, height: 1.5)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    final phone = Phone.of(context);
    final now = Matches.now;
    final halls = _m.hallsOf(_g);
    final day = _m.on(_g.start);
    final league = _g.cup.isNotEmpty ? _g.cup : day?.leagues[_g.league]?.name ?? '';
    final size = MediaQuery.sizeOf(context);
    final top = topOf(context);
    final high = phone ? 520.0 + top : (size.height * .8).clamp(560.0, 760.0);
    final ringing = _m.teams.contains(_g.home) && _m.teams.contains(_g.away);
    final live = _g.isLive(now);
    final over = _g.at(now) == Stage.done || _g.at(now) == Stage.off;
    final score = _g.scored && (live || over);

    Widget name(Team t) => Column(mainAxisSize: MainAxisSize.min, children: [
          Crest(t, size: phone ? 62 : 138),
          SizedBox(height: phone ? 6 : 14),
          Text(t.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: phone ? 21 : 38, fontWeight: FontWeight.w800, height: 1.3, shadows: const [Shadow(color: Color(0x990A0A0C), blurRadius: 14)])),
        ]);
    Widget middle(double s) => FittedBox(
        fit: BoxFit.scaleDown,
        child: score
            ? Score(_g, size: s, hidden: _hidden)
            : Text(live ? 'مباشر' : _g.at(now) == Stage.off ? 'مؤجلة' : clockOf(_g.start), textDirection: live ? null : TextDirection.ltr,
                style: TextStyle(fontSize: s * .5, fontWeight: FontWeight.w800, height: 1.2)));
    final play = halls.isEmpty || over
        ? const SizedBox.shrink()
        : FilledButton.icon(
            onPressed: () => unawaited(enterMatch(context, _g, halls, 0)),
            style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                minimumSize: Size(phone ? double.infinity : 280, phone ? 60 : 68),
                textStyle: TextStyle(fontFamily: 'Alexandria', fontSize: phone ? 20 : 23, fontWeight: FontWeight.w800)),
            icon: Icon(Icons.play_arrow_rounded, size: phone ? 28 : 34),
            label: Text(live ? 'ادخل الملعب' : 'افتح القناة'));
    final state = standing(_g, now);
    final heading = [if (league.isNotEmpty && !phone) league, if (!live && !over) dayName(_g.start, now), if (!(score == false && live)) state].join('، ');
    final scene = SizedBox(
      height: high,
      child: Stack(children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _flash,
            builder: (_, __) {
              final t = _flash.value;
              // Three beats, each weaker than the last.
              final f = t >= 1 ? 0.0 : (1 - t) * (.5 + .5 * (1 - ((t * 3) % 1)));
              return Arena(_g, sky: top, flash: f > 0 ? (_scorer, f) : null);
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(phone ? 16 : 48, top + (phone ? 30 : 44), phone ? 16 : 48, 0),
          child: Column(children: [
            Row(children: [
              RoundButton(Icons.arrow_back_rounded, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), color: C.bg),
              Expanded(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                    decoration: BoxDecoration(color: C.bg.withValues(alpha: phone ? 1 : .5), borderRadius: BorderRadius.circular(18)),
                    child: Text(heading, textAlign: TextAlign.center, style: TextStyle(fontSize: phone ? 14.5 : 18, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              RoundButton(ringing ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                  ringing ? 'إيقاف التذكير بالفريقين' : 'ذكّرني بمباريات الفريقين', _bell,
                  color: ringing ? C.red : C.bg),
            ]),
            if (phone) ...[
              const SizedBox(height: 34),
              SizedBox(height: 180, child: Center(child: middle(166))),
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: name(_g.home)), const SizedBox(width: 20), Expanded(child: name(_g.away))]),
              const Spacer(),
              play,
              const SizedBox(height: 26),
            ] else ...[
              Expanded(
                child: Row(children: [
                  Expanded(child: name(_g.home)),
                  ConstrainedBox(constraints: BoxConstraints(maxWidth: size.width * .4, minWidth: 200), child: Center(child: middle(250))),
                  Expanded(child: name(_g.away)),
                ]),
              ),
              if (_hidden && score) Padding(padding: const EdgeInsets.only(bottom: 14), child: TextButton(onPressed: () => setState(() => _shown = true), child: const Text('إظهار النتيجة'))),
              play,
              const SizedBox(height: 40),
            ],
          ]),
        ),
      ]),
    );
    final table = day?.leagues[_g.league]?.table ?? false
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: Btn('ترتيب $league', () => openLeague(context, _g.league, mark: {_g.home.id, _g.away.id}), icon: Icons.format_list_numbered_rtl_rounded, tone: Tone.quiet, height: 46))
        : const SizedBox.shrink();
    final story = _story(), where = _where(halls);
    return Scaffold(
      body: ListView(padding: EdgeInsets.only(bottom: 40 + MediaQuery.paddingOf(context).bottom), children: [
        scene,
        if (phone && _hidden && score) Center(child: TextButton(onPressed: () => setState(() => _shown = true), child: const Text('إظهار النتيجة'))),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: phone ? 16 : 48),
          child: phone
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [where, const SizedBox(height: 14), story, const SizedBox(height: 16), table])
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1240),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 58, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [where, const SizedBox(height: 12), table])),
                      const SizedBox(width: 28),
                      Expanded(flex: 42, child: story),
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }
}

class _Quality extends StatelessWidget {
  const _Quality(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
            backgroundColor: on ? C.text : C.raised,
            foregroundColor: on ? C.bg : C.text,
            minimumSize: const Size(52, 44),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
}

/// Lets the viewer say which channel it really is.
class ChannelPicker extends StatefulWidget {
  const ChannelPicker({super.key, required this.id});
  final String id;
  @override
  State<ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends State<ChannelPicker> {
  late final _text = TextEditingController(text: widget.id.startsWith('bein') ? 'bein' : '');
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final words = _text.text.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
    final names = {for (final c in s.categories) c.id: c.name};
    final list = s.groups.where((g) => words.every('${g.name} ${names[g.variants.first.channel.categoryId] ?? ''}'.toLowerCase().contains)).take(200).toList();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('أي قناة هي ${hallName(widget.id)}؟', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            TextField(controller: _text, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'ابحث في قنواتك', prefixIcon: Icon(Icons.search_rounded))),
            const SizedBox(height: 10),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('لا توجد قناة بهذا الاسم', style: TextStyle(color: C.muted)))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) => ListTile(
                          title: Text(list[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(names[list[i].variants.first.channel.categoryId] ?? '', maxLines: 1, style: const TextStyle(color: C.muted)),
                          onTap: () => Navigator.pop(context, list[i]))),
            ),
            Row(children: [
              TextButton(
                  onPressed: () {
                    s.matches.pick(widget.id, null);
                    Navigator.pop(context);
                  },
                  child: const Text('الاختيار التلقائي')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
            ]),
          ]),
        ),
      ),
    );
  }
}
