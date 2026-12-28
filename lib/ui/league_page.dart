import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/matches_client.dart';
import '../state/app_state.dart';
import '../state/matches.dart';
import 'match_bits.dart';
import 'open.dart';
import 'phone.dart';
import 'widgets.dart';
import 'window.dart';

const tableLeagues = {
  's24': 'الإنجليزي', 's1': 'الإسباني', 's87': 'السعودي', 's18': 'أبطال أوروبا', 's3': 'الإيطالي', 's2': 'الألماني', 's9': 'الفرنسي',
  's22': 'الدوري الأوروبي', 's68084': 'أبطال آسيا', 'bnba': 'NBA',
};

void openLeague(BuildContext context, String id, {Set<String> mark = const {}}) =>
    unawaited(push(context, EscapeOut(child: LeaguePage(id: id, mark: mark))));
void openTeams(BuildContext context) => unawaited(push(context, const EscapeOut(child: TeamsPage())));

Widget _leagues(BuildContext context, Map<String, String> all, String on, void Function(String) go) => SizedBox(
      height: 44,
      child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: padOf(context)),
          itemCount: all.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final e = all.entries.elementAt(i);
            return Choice(e.value, on: e.key == on, onTap: () => go(e.key));
          }),
    );

/// Reads one league's table and shows [then] with it.
class _TableOf extends StatefulWidget {
  const _TableOf(this.id, this.then, {super.key});
  final String id;
  final Widget Function(LeagueTable) then;
  @override
  State<_TableOf> createState() => _TableOfState();
}

class _TableOfState extends State<_TableOf> {
  late final Matches _m = AppScope.read(context).matches;
  late LeagueTable? _table = _m.tableNow(widget.id);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final t = await _m.table(widget.id);
    if (!mounted) return;
    setState(() {
      _table = t ?? _table;
      _failed = t == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_table case final t? when t.groups.any((g) => g.$2.isNotEmpty)) return widget.then(t);
    if (_table != null) return const Padding(padding: EdgeInsets.all(70), child: Center(child: Text('لم يبدأ الموسم بعد', style: TextStyle(fontSize: 18))));
    if (!_failed) return const Padding(padding: EdgeInsets.all(80), child: Center(child: CircularProgressIndicator()));
    return Padding(
      padding: const EdgeInsets.all(60),
      child: Column(children: [
        const Text('تعذّر جلب الترتيب', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        Btn('إعادة المحاولة', () {
          setState(() => _failed = false);
          unawaited(_load());
        }, tone: Tone.quiet),
      ]),
    );
  }
}

class LeaguePage extends StatefulWidget {
  const LeaguePage({super.key, required this.id, this.mark = const {}});
  final String id;

  /// Teams to point out besides the viewer's own.
  final Set<String> mark;
  @override
  State<LeaguePage> createState() => _LeaguePageState();
}

class _LeaguePageState extends State<LeaguePage> {
  late String _id = widget.id;

  Widget _rows(List<Placing> rows, {required bool nba}) {
    final m = AppScope.of(context).matches;
    final phone = Phone.of(context);
    final cell = phone ? 42.0 : 78.0;
    Widget num_(String t, {bool bold = false, Color? color}) => SizedBox(
        width: cell,
        child: Text(t, textAlign: TextAlign.center, textDirection: TextDirection.ltr,
            style: TextStyle(fontSize: phone ? 14.5 : 16, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color)));
    Widget line({required Widget place, required Widget team, required List<Widget> cells, Color? color, double height = 52}) => Container(
          height: height,
          color: color,
          padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 18),
          child: Row(children: [SizedBox(width: phone ? 28 : 42, child: place), Expanded(child: team), ...cells]),
        );
    final heads = nba ? const ['لعب', 'فاز', 'خسر', 'النسبة'] : phone ? const ['لعب', 'الفارق', 'النقاط'] : const ['لعب', 'فاز', 'تعادل', 'خسر', 'الفارق', 'النقاط'];
    const head = TextStyle(color: C.muted, fontSize: 13);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        line(height: 44, place: const Text('#', style: head), team: const Text('الفريق', style: head), cells: [
          for (final h in heads) SizedBox(width: cell, child: Text(h, textAlign: TextAlign.center, maxLines: 1, style: head.copyWith(fontSize: phone ? 12 : 13))),
        ]),
        for (final r in rows) ...[
          const Divider(height: 1, color: Color(0xFF2A2A2F)),
          line(
            color: m.teams.contains(r.team) ? const Color(0xFF3A1014) : widget.mark.contains(r.team.id) ? const Color(0xFF232327) : null,
            place: Text('${r.place}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            team: Row(children: [
              Crest(r.team, size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text(r.team.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 15.5 : 17, fontWeight: FontWeight.w600))),
            ]),
            cells: nba
                ? [num_('${r.played}'), num_('${r.won}'), num_('${r.lost}'), num_('${r.points}%', bold: true)]
                : [
                    num_('${r.played}'),
                    if (!phone) ...[num_('${r.won}'), num_('${r.draw ?? 0}'), num_('${r.lost}')],
                    num_('${(r.diff ?? 0) > 0 ? '+' : ''}${r.diff ?? 0}'),
                    num_('${r.points}', bold: true),
                  ],
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    final names = {
      if (!tableLeagues.containsKey(_id)) _id: AppScope.of(context).matches.tableNow(_id)?.name ?? 'البطولة',
      ...tableLeagues,
    };
    return Scaffold(
      body: ListView(padding: EdgeInsets.only(top: topOf(context) + (phone ? 8 : 26), bottom: 40 + MediaQuery.paddingOf(context).bottom), children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padOf(context)),
          child: Row(children: [
            RoundButton(Icons.arrow_back_rounded, 'رجوع', () => unawaited(Navigator.of(context).maybePop()), color: C.panel),
            const SizedBox(width: 14),
            Text('الترتيب', style: TextStyle(fontSize: phone ? 27 : 36, fontWeight: FontWeight.w800, height: 1.3)),
          ]),
        ),
        const SizedBox(height: 14),
        _leagues(context, names, _id, (x) => setState(() => _id = x)),
        const SizedBox(height: 18),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 24),
              child: _TableOf(_id, key: ValueKey(_id), (t) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (name, rows) in t.groups) ...[
                      if (name.isNotEmpty)
                        Padding(padding: const EdgeInsets.fromLTRB(6, 8, 6, 10), child: Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                      _rows(rows, nba: _id == 'bnba'),
                      const SizedBox(height: 16),
                    ],
                  ])),
            ),
          ),
        ),
      ]),
    );
  }
}

/// The viewer's teams, chosen league by league.
class TeamsPage extends StatefulWidget {
  const TeamsPage({super.key});
  @override
  State<TeamsPage> createState() => _TeamsPageState();
}

class _TeamsPageState extends State<TeamsPage> {
  String _id = 's24';
  static const _all = {...tableLeagues, 's35': 'منتخبات أوروبا'};

  void _done() {
    final s = AppScope.read(context);
    s.matches.answered();
    if (s.matches.teams.isNotEmpty) unawaited(s.bells.forTeams());
    unawaited(Navigator.of(context).maybePop());
  }

  Widget _tile(Team t, Matches m) {
    final on = m.teams.contains(t);
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on ? const Color(0xFF3A1014) : C.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? C.bright : C.panel, width: 2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => m.toggle(t),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Crest(t, size: 46),
              const SizedBox(height: 8),
              Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = AppScope.of(context).matches;
    final phone = Phone.of(context);
    final pad = EdgeInsets.symmetric(horizontal: padOf(context));
    Widget grid(List<Team> teams) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: phone ? 126 : 158, mainAxisExtent: 118, crossAxisSpacing: 10, mainAxisSpacing: 10),
        itemCount: teams.length,
        itemBuilder: (_, i) => _tile(teams[i], m));
    final n = m.teams.length;
    return Scaffold(
      body: Column(children: [
        Expanded(
          child: ListView(padding: EdgeInsets.only(top: topOf(context) + (phone ? 8 : 26), bottom: 24), children: [
            Padding(
              padding: pad,
              child: Row(children: [
                RoundButton(Icons.arrow_back_rounded, 'رجوع', _done, color: C.panel),
                const SizedBox(width: 14),
                Text('اختر فرقك', style: TextStyle(fontSize: phone ? 27 : 36, fontWeight: FontWeight.w800, height: 1.3)),
              ]),
            ),
            Padding(
              padding: pad.copyWith(top: 8, bottom: 16),
              child: const Text('تظهر مبارياتها أولًا، ونذكّرك قبل أن تبدأ بـ10 دقائق.', style: TextStyle(color: C.muted, fontSize: 15, height: 1.6)),
            ),
            if (m.teams.isNotEmpty) ...[
              Padding(padding: pad, child: const Text('فرقي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              const SizedBox(height: 10),
              Padding(padding: pad, child: grid(m.teams)),
              const SizedBox(height: 22),
            ],
            _leagues(context, _all, _id, (x) => setState(() => _id = x)),
            const SizedBox(height: 16),
            Padding(
              padding: pad,
              child: _TableOf(_id, key: ValueKey(_id), (t) => grid([for (final g in t.groups) for (final r in g.$2) r.team]..sort((a, b) => a.name.compareTo(b.name)))),
            ),
          ]),
        ),
        Container(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF2A2A2F)))),
          padding: EdgeInsets.fromLTRB(padOf(context), 14, padOf(context), 14 + MediaQuery.paddingOf(context).bottom),
          child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Btn(n == 0 ? 'متابعة بدون فرق' : 'حفظ، اخترت $n', _done, wide: true, height: 54)),
          ),
        ),
      ]),
    );
  }
}
