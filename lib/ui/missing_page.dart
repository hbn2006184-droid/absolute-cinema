import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'phone.dart';
import 'widgets.dart';

/// The viewer's Letterboxd films that the subscription does not have.
class MissingPage extends StatefulWidget {
  const MissingPage({super.key});
  @override
  State<MissingPage> createState() => _MissingPageState();
}

class _MissingPageState extends State<MissingPage> {
  bool _wanted = false;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), lb = s.letterboxd;
    final seen = lb.missing(wanted: false), wanted = lb.missing(wanted: true), list = _wanted ? wanted : seen;
    return Scaffold(
      appBar: AppBar(title: const Text('ما موجودات باشتراكك')),
      body: CustomScrollView(slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padOf(context), 8, padOf(context), 18),
          sliver: SliverList.list(children: [
            Text(
                lb.waiting > 0
                    ? 'دنتعرف على أفلامك، باقي ${lb.waiting}. القائمة تقل كل ما نلكي فلم'
                    : 'دورنا على كل واحد برقمه واسمه. إذا متأكد واحد منهم موجود عندك، ابحث عنه وشوف شلون مكتوب',
                style: const TextStyle(color: C.muted, fontSize: 15, height: 1.6)),
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 10, children: [
              Choice('شفتهن ${seen.length}', on: !_wanted, onTap: () => setState(() => _wanted = false)),
              Choice('Watchlist ${wanted.length}', on: _wanted, onTap: () => setState(() => _wanted = true)),
            ]),
          ]),
        ),
        if (list.isEmpty)
          const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(40), child: Text('كلهن موجودات باشتراكك', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 16))))
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(padOf(context), 0, padOf(context), 40),
            sliver: SliverGrid.builder(
                gridDelegate: posterGrid(context, posterWidth(context)),
                itemCount: list.length,
                itemBuilder: (c, i) => PosterCard(list[i], dim: true, onTap: () => openTitle(c, list[i]))),
          ),
      ]),
    );
  }
}
