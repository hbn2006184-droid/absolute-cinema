import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/matches_client.dart';
import '../state/app_state.dart';
import '../state/matches.dart';
import 'league_page.dart';
import 'match_bits.dart';
import 'match_page.dart';
import 'motion.dart';
import 'phone.dart';
import 'ticket.dart';
import 'widgets.dart';

/// Tonight's shows: every match is a ticket.
class MatchesPage extends StatefulWidget {
  const MatchesPage({super.key});
  @override
  State<MatchesPage> createState() => _MatchesPageState();
}

class _MatchesPageState extends State<MatchesPage> {
  late final Matches _m = AppScope.read(context).matches;
  late DateTime _day = Matches.dayOf(Matches.now);
  Sport? _sport;
  bool _mine = false;

  @override
  void initState() {
    super.initState();
    _m.watch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _m.look(_day);
    });
  }

  @override
  void dispose() {
    _m.unwatch();
    _strip.dispose();
    super.dispose();
  }

  void _show(DateTime d) {
    setState(() => _day = d);
    _m.look(d);
  }

  void _only(Sport? s, bool mine) => setState(() {
        _sport = s;
        _mine = mine;
      });

  final _strip = ScrollController(initialScrollOffset: 74);
  bool get _phone => Phone.of(context);

  Widget _filters() {
    final chips = [
      Choice('الكل', on: _sport == null && !_mine, onTap: () => _only(null, false)),
      Choice('فرقي', on: _mine, onTap: () {
        if (_m.teams.isEmpty) return openTeams(context);
        _only(null, !_mine);
      }),
      for (final s in Sport.values)
        Choice(s.label, on: _sport == s, onTap: () => _only(_sport == s ? null : s, false)),
      Choice(_m.hidden ? 'إظهار النتائج' : 'إخفاء النتائج', on: _m.hidden, onTap: () => _m.hide(!_m.hidden)),
    ];
    return _phone
        ? SizedBox(
            height: 44,
            child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: padOf(context)),
                itemCount: chips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => chips[i]))
        : Wrap(spacing: 10, runSpacing: 10, children: chips);
  }

  Widget _days() {
    final today = Matches.dayOf(Matches.now);
    Widget one(DateTime d) {
      final on = d == _day;
      return Semantics(
        selected: on,
        child: Lift(
          radius: 12,
          scale: 1.03,
          child: TextButton(
            onPressed: () => _show(d),
            style: TextButton.styleFrom(
                backgroundColor: on ? C.red : C.panel,
                foregroundColor: Colors.white,
                padding: EdgeInsets.zero,
                minimumSize: Size(_phone ? 66 : 84, 62),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(dayName(d, today), style: TextStyle(fontSize: _phone ? 13 : 14, fontWeight: FontWeight.w500, height: 1.5)),
              Text('${d.day}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3)),
            ]),
          ),
        ),
      );
    }

    DateTime at(int i) => DateTime(today.year, today.month, today.day + i);
    if (!_phone) {
      return Row(children: [
        for (var i = -2; i <= 6; i++) ...[if (i > -2) const SizedBox(width: 10), Expanded(child: one(at(i)))],
      ]);
    }
    return SizedBox(
      height: 62,
      child: ListView.separated(
          scrollDirection: Axis.horizontal,
          controller: _strip,
          padding: EdgeInsets.symmetric(horizontal: padOf(context)),
          itemCount: 9,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => one(at(i - 2))),
    );
  }

  Widget _message(String text, {String? more, Widget? action}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 24),
        child: Column(children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
          if (more != null) ...[
            const SizedBox(height: 8),
            Text(more, textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 15, height: 1.7)),
          ],
          if (action != null) ...[const SizedBox(height: 20), action],
        ]),
      );

  /// Before the first answer: how the tickets will stand.
  Widget _waiting() => Column(children: [
        Container(height: _phone ? 400 : 320, decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14))),
        const SizedBox(height: 18),
        Row(children: [
          for (var i = 0; i < (_phone ? 2 : 4); i++) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(child: Container(height: 170, decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(12)))),
          ],
        ]),
      ]);

  List<Widget> _tickets(GameDay d) {
    final now = Matches.now;
    final all = d.games.where((g) => (_sport == null || g.sport == _sport) && (!_mine || _m.mine(g))).toList();
    if (all.isEmpty) {
      return [
        _message(_mine ? 'لا توجد مباريات لفرقك في هذا اليوم' : 'لا توجد مباريات في هذا اليوم',
            action: _mine ? Btn('تعديل فرقي', () => openTeams(context), tone: Tone.quiet) : null),
      ];
    }
    final big = _m.first(all);
    int order(Game a, Game b) {
      final mine = (_m.mine(b) ? 1 : 0) - (_m.mine(a) ? 1 : 0);
      if (mine != 0) return mine;
      final l = (d.leagues[a.league]?.order ?? 30) - (d.leagues[b.league]?.order ?? 30);
      return l != 0 ? l : a.start.compareTo(b.start);
    }

    final rest = all.where((g) => !identical(g, big));
    final live = rest.where((g) => g.isLive(now)).toList()..sort(order);
    final soon = rest.where((g) => g.at(now) == Stage.soon).toList()
      ..sort((a, b) => a.start != b.start ? a.start.compareTo(b.start) : order(a, b));
    final done = rest.where((g) => const {Stage.done, Stage.off}.contains(g.at(now))).toList()..sort(order);
    String league(Game g) => g.cup.isNotEmpty ? g.cup : d.leagues[g.league]?.name ?? '';

    Widget list(String title, List<Game> games) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: TextStyle(fontSize: _phone ? 20 : 24, fontWeight: FontWeight.w800, height: 1.4)),
          const SizedBox(height: 12),
          for (final g in games)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: StubRow(g, league: league(g), mine: _m.mine(g), hidden: _m.hidden)),
        ]);
    final gap = SizedBox(height: _phone ? 16 : 22);
    return [
      if (big != null) ...[BigTicket(big, league: league(big)), gap],
      if (live.isNotEmpty) ...[
        LayoutBuilder(builder: (_, box) {
          var n = _phone ? 2 : max(2, min(4, box.maxWidth ~/ 250));
          // None should be left alone on a line of its own.
          if (n > 2 && live.length % n == 1) n--;
          final space = _phone ? 12.0 : 18.0;
          final each = (box.maxWidth - space * (n - 1)) / n;
          return Wrap(spacing: space, runSpacing: space, children: [
            for (final (i, g) in live.indexed)
              SizedBox(
                  width: _phone && i == live.length - 1 && i.isEven ? box.maxWidth : each - .01, child: SmallTicket(g, hidden: _m.hidden)),
          ]);
        }),
        gap,
      ],
      if (MediaQuery.sizeOf(context).width >= 1150 && soon.isNotEmpty && done.isNotEmpty)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: list('العروض القادمة', soon)),
          const SizedBox(width: 28),
          Expanded(child: list('انتهى العرض', done)),
        ])
      else ...[
        if (soon.isNotEmpty) ...[list('العروض القادمة', soon), gap],
        if (done.isNotEmpty) list('انتهى العرض', done),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final phone = _phone;
    final pad = EdgeInsets.symmetric(horizontal: padOf(context));
    final d = _m.on(_day);
    final now = Matches.now;
    final live = d?.games.any((g) => g.isLive(now) && g.sport != Sport.tennis) ?? false;
    final tables = [for (final l in (d?.leagues.values.toList() ?? <League>[])..sort((a, b) => a.order - b.order)) if (l.table) l.id];
    final toTables = Btn('الترتيب', () => openLeague(context, tables.firstOrNull ?? 's24'), icon: Icons.format_list_numbered_rtl_rounded, tone: Tone.quiet, height: 44);
    final toTeams = Btn('فرقي', () => openTeams(context), icon: Icons.star_rounded, tone: Tone.quiet, height: 44);
    return ListView(
      padding: EdgeInsets.only(top: topOf(context) + (phone ? 70 : 104), bottom: 44 + tabsOf(context)),
      children: [
        if (!phone) ...[
          Padding(
            padding: pad,
            child: Row(children: [
              Expanded(
                  child: Text(_day == Matches.dayOf(now) ? 'عروض الليلة' : 'عروض ${dayName(_day, now)}',
                      style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w800, height: 1.3))),
              toTeams,
              const SizedBox(width: 10),
              toTables,
            ]),
          ),
          const SizedBox(height: 14),
          Padding(padding: pad, child: _filters()),
        ] else ...[
          Padding(padding: pad, child: Row(children: [toTables, const SizedBox(width: 8), toTeams])),
          const SizedBox(height: 12),
          _filters(),
        ],
        const SizedBox(height: 14),
        if (phone) _days() else Padding(padding: pad, child: _days()),
        const SizedBox(height: 20),
        Padding(
          padding: pad,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!_m.asked && _m.teams.isEmpty) ...[_FirstTeams(_m), const SizedBox(height: 18)],
            if (d == null)
              _m.failed
                  ? _message('تعذّر جلب المباريات',
                      more: 'تأكد من الإنترنت ثم أعد المحاولة',
                      action: Btn('إعادة المحاولة', () => unawaited(_m.load(_day)), tone: Tone.quiet))
                  : _waiting()
            else
              ..._tickets(d),
            if (live && d?.checked != null)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Text(_age(now.difference(d!.checked!)), style: const TextStyle(color: C.muted, fontSize: 13)),
              ),
            if (d != null && d.games.isNotEmpty && s.groups.isNotEmpty && _m.halls.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 18),
                child: Text('لم نعثر على قنوات beIN أو ثمانية في اشتراكك، لذلك تظهر المباريات بلا زر مشاهدة.',
                    style: TextStyle(color: C.muted, fontSize: 14, height: 1.7)),
              ),
          ]),
        ),
      ],
    );
  }

  static String _age(Duration d) => switch (d.inMinutes) {
        <= 1 => 'النتائج محدّثة قبل أقل من دقيقتين',
        <= 10 => 'آخر تحديث للنتائج قبل ${d.inMinutes} دقائق',
        final m => 'آخر تحديث للنتائج قبل $m دقيقة',
      };
}

class _FirstTeams extends StatelessWidget {
  const _FirstTeams(this.m);
  final Matches m;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14)),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 20, runSpacing: 14, children: [
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('اختر فرقك', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.5)),
            Text('تظهر مبارياتها أولًا، ونذكّرك قبل أن تبدأ', style: TextStyle(color: C.muted, fontSize: 14, height: 1.6)),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Btn('اختيار', () => openTeams(context), height: 44),
            const SizedBox(width: 8),
            TextButton(onPressed: m.answered, child: const Text('لاحقًا')),
          ]),
        ]),
      );
}

/// Pressing the paper opens the match; the red button goes straight in.
class BigTicket extends StatelessWidget {
  const BigTicket(this.game, {super.key, required this.league});
  final Game game;
  final String league;

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context).matches;
    final phone = Phone.of(context);
    final now = Matches.now;
    final live = game.isLive(now);
    final halls = m.hallsOf(game);
    final hall = halls.firstOrNull?.label ?? (game.channels.isEmpty ? null : hallName(game.channels.first));
    TextStyle ink(double size, [FontWeight w = FontWeight.w800]) => TextStyle(color: C.bg, fontSize: size, fontWeight: w, height: 1.35);
    const faint = TextStyle(color: Color(0xFF55524E), fontSize: 14, height: 1.4);
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(color: live ? C.red : C.bg, borderRadius: BorderRadius.circular(6)),
      child: Text(live ? 'عرض مباشر' : 'العرض القادم', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
    );
    final score = game.scored && live;
    Widget middle(double size) => score
        ? Score(game, size: size, color: C.bg, second: C.red, dash: C.red, hidden: m.hidden)
        : live
            ? Text('مباشر', style: ink(size * .42))
            : Text(clockOf(game.start), textDirection: TextDirection.ltr, style: ink(size * .62));
    Widget fact(String head, String text, {bool end = false}) =>
        Column(crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
          Text(head, style: faint),
          Text(text, textDirection: RegExp('[a-z]').hasMatch(text) ? TextDirection.ltr : null, style: ink(phone ? 23 : 28)),
        ]);
    final state = standing(game, now);
    final facts = Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      if (hall != null) fact('القاعة', hall),
      if (phone) const SizedBox(width: 14),
      if (phone) Expanded(child: SizedBox(height: 42, child: CustomPaint(size: Size.infinite, painter: const Bars(C.bg)))),
      if (phone) const SizedBox(width: 14),
      if (state.startsWith('الدقيقة')) fact('الدقيقة', state.substring(8), end: true) else fact(live ? 'الآن' : 'تبدأ', state, end: true),
    ]);
    final button = halls.isEmpty
        ? Text(game.channels.isEmpty ? 'لا توجد قناة ناقلة معروفة' : 'القناة غير موجودة في اشتراكك',
            textAlign: TextAlign.center, style: ink(15, FontWeight.w600))
        : Btn(live ? 'ادخل الآن' : 'افتح القناة', () => unawaited(enterMatch(context, game, halls, 0)),
            icon: Icons.play_arrow_rounded, wide: true, height: phone ? 54 : 58);
    final name = '${game.home.name} ضد ${game.away.name}';

    Widget paperOf({required CustomClipper<Path> clip, required Widget child}) => Lift(
          radius: 14,
          scale: 1.01,
          child: Semantics(
            button: true,
            label: name,
            child: ClipPath(
              clipper: clip,
              child: Material(
                  color: paper, child: InkWell(onTap: () => openMatch(context, game), splashColor: const Color(0x14000000), child: child)),
            ),
          ),
        );

    if (phone) {
      const upper = 262.0;
      return paperOf(
        clip: const Bites(top: upper, notch: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: upper,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ink(14, FontWeight.w600))),
                  const SizedBox(width: 10),
                  tag,
                ]),
                Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: middle(112)))),
                Row(children: [
                  Crest(game.home, size: 34),
                  const SizedBox(width: 8),
                  Expanded(child: Text(game.home.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ink(20))),
                  const SizedBox(width: 10),
                  Expanded(child: Text(game.away.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: ink(20))),
                  const SizedBox(width: 8),
                  Crest(game.away, size: 34),
                ]),
              ]),
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Dashes()),
          Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 20), child: Column(children: [facts, const SizedBox(height: 14), button])),
        ]),
      );
    }
    return LayoutBuilder(builder: (_, box) {
      final stub = min(300.0, box.maxWidth * .3);
      Widget team(Team t, bool end) => Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              Crest(t, size: 76),
              const SizedBox(height: 12),
              Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: end ? TextAlign.end : TextAlign.start,
                  style: ink(box.maxWidth > 1000 ? 38 : 27)),
            ]),
          );
      return paperOf(
        clip: Bites(left: stub, notch: 17),
        child: SizedBox(
          height: 330,
          child: Row(children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(30, 22, 32, 22),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: Text(league, maxLines: 1, overflow: TextOverflow.ellipsis, style: ink(17, FontWeight.w600))),
                    tag,
                  ]),
                  Expanded(
                    child: Row(children: [
                      team(game.home, false),
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: box.maxWidth * .32), child: FittedBox(fit: BoxFit.scaleDown, child: middle(box.maxWidth > 1000 ? 158 : 110)))),
                      team(game.away, true),
                    ]),
                  ),
                ]),
              ),
            ),
            const Dashes(down: true),
            SizedBox(
              width: stub,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(26, 22, 26, 24),
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  facts,
                  const SizedBox(height: 54, width: double.infinity, child: CustomPaint(painter: Bars(C.bg))),
                  button,
                ]),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

Widget _stripe(Team t, {double width = 10, double height = 22}) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: colorOf(t), border: Border.all(color: const Color(0x33808080), width: .8)));

/// A match being played.
class SmallTicket extends StatelessWidget {
  const SmallTicket(this.game, {super.key, this.hidden = false});
  final Game game;
  final bool hidden;
  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context).matches;
    final phone = Phone.of(context);
    final halls = m.hallsOf(game);
    final hall = halls.firstOrNull?.label ?? (game.channels.isEmpty ? '' : hallName(game.channels.first));
    final upper = phone ? 116.0 : 128.0;
    TextStyle ink(double s) => TextStyle(color: C.bg, fontSize: s, fontWeight: FontWeight.w800, height: 1.35);
    Widget line(Team t, int? n) => Row(children: [
          Crest(t, size: phone ? 22 : 26),
          SizedBox(width: phone ? 6 : 9),
          Expanded(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(t.name, maxLines: 1, style: ink(phone ? 14.5 : 18)))),
          const SizedBox(width: 6),
          if (n != null) Text(hidden ? '؟' : '$n', style: ink(n > 99 ? (phone ? 18 : 23) : (phone ? 23 : 29))),
        ]);
    return Lift(
      radius: 12,
      scale: 1.02,
      child: Semantics(
        button: true,
        label: '${game.home.name} ضد ${game.away.name}',
        child: ClipPath(
          clipper: Bites(top: upper, notch: phone ? 9 : 11, radius: 12),
          child: Material(
            color: paper,
            child: InkWell(
              onTap: () => openMatch(context, game),
              child: Column(children: [
                SizedBox(
                  height: upper,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(phone ? 12 : 16, 11, phone ? 12 : 16, 8),
                    child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(standing(game, Matches.now),
                              maxLines: 1, style: const TextStyle(color: C.red, fontWeight: FontWeight.w700, fontSize: 14, height: 1.4))),
                      line(game.home, game.hs),
                      line(game.away, game.as),
                    ]),
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Dashes(width: 2)),
                SizedBox(
                  height: 46,
                  child: Row(children: [
                    SizedBox(width: phone ? 12 : 16),
                    Expanded(child: Text(hall, maxLines: 1, overflow: TextOverflow.ellipsis, style: ink(phone ? 14 : 16))),
                    if (halls.isNotEmpty)
                      TextButton.icon(
                          onPressed: () => unawaited(enterMatch(context, game, halls, 0)),
                          style: TextButton.styleFrom(foregroundColor: C.red, padding: EdgeInsets.symmetric(horizontal: phone ? 8 : 14)),
                          icon: const Icon(Icons.play_arrow_rounded, size: 22),
                          label: const Text('ادخل', style: TextStyle(fontWeight: FontWeight.w800))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A match to come, or a finished one with its stub torn off.
class StubRow extends StatelessWidget {
  const StubRow(this.game, {super.key, required this.league, this.mine = false, this.hidden = false});
  final Game game;
  final String league;
  final bool mine, hidden;
  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context).matches;
    final phone = Phone.of(context);
    final now = Matches.now;
    final stage = game.at(now);
    final over = stage == Stage.done || stage == Stage.off;
    final scored = over && game.scored;
    final halls = over ? const <Hall>[] : m.hallsOf(game);
    final hall = halls.firstOrNull?.label ?? (game.channels.isEmpty ? '' : hallName(game.channels.first));
    final stub = phone ? 88.0 : 118.0;
    final fg = over ? const Color(0xFFB9B5B1) : C.text;
    final small = TextStyle(fontSize: 13, height: 1.5, color: over ? C.muted : C.redText);
    final star = mine ? const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Icon(Icons.star_rounded, size: 16, color: Color(0xFFF4C542))) : const SizedBox.shrink();
    final note = league;

    final Widget body;
    if (phone) {
      Widget line(Team t, int? n) => Row(children: [
            _stripe(t, height: 18, width: 8),
            const SizedBox(width: 9),
            Expanded(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.5, color: fg))),
            if (scored) Text(hidden ? '؟' : '$n', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg)),
          ]);
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(children: [
          Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            line(game.home, game.hs),
            line(game.away, game.as),
            Row(children: [star, Expanded(child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 12, height: 1.5)))]),
          ])),
          if (!over) ...[
            const SizedBox(width: 8),
            Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(clockOf(game.start), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.3)),
              if (game.start.difference(now).inHours < 2) Text(untilStart(game, now), style: small.copyWith(fontSize: 12)),
            ]),
          ],
        ]),
      );
    } else {
      Widget name(Team t, bool end) => Expanded(
            child: Row(mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
              if (!end) ...[Crest(t, size: 28), const SizedBox(width: 10)],
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t.name, maxLines: 1, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: fg)))),
              if (end) ...[const SizedBox(width: 10), Crest(t, size: 28)],
            ]),
          );
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Row(children: [
          star,
          name(game.home, false),
          SizedBox(
            width: 132,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (scored)
                Text(hidden ? '؟ - ؟' : '${game.hs} - ${game.as}', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.35, color: fg))
              else
                Text(over ? standing(game, now) : clockOf(game.start), textDirection: over ? null : TextDirection.ltr,
                    style: TextStyle(fontSize: over ? 17 : 21, fontWeight: FontWeight.w800, height: 1.35, color: fg)),
              Text(!over && game.start.difference(now).inHours < 2 ? untilStart(game, now) : note,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: !over && game.start.difference(now).inHours < 2 ? small : const TextStyle(color: C.muted, fontSize: 12.5, height: 1.5)),
            ]),
          ),
          name(game.away, true),
        ]),
      );
    }
    return Lift(
      radius: 10,
      scale: 1.01,
      child: ClipPath(
        clipper: over ? const Bites(notch: 0, rough: true, radius: 10) : Bites(left: stub, notch: 8, radius: 10),
        child: Material(
          color: over ? const Color(0xFF141417) : const Color(0xFF1C1C20),
          child: InkWell(
            onTap: () => openMatch(context, game),
            child: SizedBox(
              height: phone ? 84 : 76,
              child: Row(children: [
                Expanded(child: body),
                if (!over) ...[
                  const Dashes(down: true, color: Color(0xFF55555C), width: 2),
                  SizedBox(
                      width: stub,
                      child: Center(
                          child: Text(hall.isEmpty ? '—' : hall,
                              maxLines: 1,
                              style: TextStyle(fontSize: phone ? 14.5 : 16, fontWeight: FontWeight.w700, color: halls.isEmpty ? C.muted : C.text)))),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
