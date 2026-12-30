import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/tmdb_client.dart';
import '../state/app_state.dart';
import '../state/census.dart';
import 'widgets.dart';

enum _View {
  sample('عينة عشوائية'),
  weak('المشكوك بيهن'),
  unknown('ما انعرفن'),
  wrong('الغلط');

  const _View(this.label);
  final String label;
}

/// How many titles of the subscription are recognised, and a sample to look at.
class CensusPage extends StatefulWidget {
  const CensusPage({super.key});
  @override
  State<CensusPage> createState() => _CensusPageState();
}

class _CensusPageState extends State<CensusPage> {
  late final Census _census = AppScope.read(context).census;
  _View _view = _View.sample;
  List<String> _shown = const [];
  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    _census.gentle = false;
    unawaited(_census.open().then((_) {
      if (mounted) setState(_pick);
    }));
  }

  @override
  void dispose() {
    _census.gentle = true;
    super.dispose();
  }

  /// Chosen once, so the pictures stay still while the work goes on.
  void _pick() {
    final sure = _census.counted.where((c) => c.known.sure && !c.wrong);
    final list = switch (_view) {
      _View.sample => sure.toList(),
      _View.weak => sure.where((c) => const {'sound', 'people', 'language', 'famous', 'category'}.contains(c.known.how)).toList(),
      _View.unknown => _census.unknown,
      _View.wrong => _census.counted.where((c) => c.wrong).toList(),
    }
      ..shuffle(Random());
    _shown = [for (final c in list.take(_view == _View.unknown ? 200 : 40)) c.title.key];
  }

  Widget _number(TitleKind k, String label) {
    final done = _census.done(k), total = _census.total(k);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 15, color: C.muted)),
          Text(done == 0 ? '—' : _census.percent(k), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, height: 1.4)),
          Text('انعرف ${_census.known(k)} من $done', style: const TextStyle(fontSize: 14.5)),
          const SizedBox(height: 10),
          ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 6, backgroundColor: C.raised, color: C.red)),
          const SizedBox(height: 6),
          Text('انفحص $done من $total${_census.others(k) == 0 ? '' : '، بيهن ${_census.others(k)} قرآن وبرامج ومباريات ما محسوبات'}', style: const TextStyle(fontSize: 13, color: C.muted)),
        ]),
      ),
    );
  }

  Widget _side(String url, String name, String note) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(aspectRatio: 2 / 3, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Art(url, cacheWidth: 260))),
          const SizedBox(height: 6),
          Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.w600)),
          Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
        ]),
      );

  Widget _pair(Counted c) {
    final raw = c.title.rawName.isEmpty ? c.title.name : c.title.rawName;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.wrong ? C.red : Colors.transparent, width: 2)),
      child: Column(children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _side(c.title.poster, raw, 'باشتراكك'),
            const Padding(padding: EdgeInsets.fromLTRB(6, 60, 6, 0), child: Icon(Icons.link_rounded, size: 20, color: C.muted)),
            _side(TmdbClient.image(c.known.poster, 'w342'), c.known.name, 'عرفه: ${c.known.year ?? ''}'),
          ]),
        ),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
              onPressed: () => _census.mark(c, !c.wrong),
              icon: Icon(c.wrong ? Icons.undo_rounded : Icons.close_rounded, size: 18),
              label: Text(c.wrong ? 'لا، صح' : 'مو نفسه')),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('قياس التعرف على الأفلام والمسلسلات')),
      body: ListenableBuilder(
        listenable: _census,
        builder: (context, _) {
          final by = {for (final c in _census.counted) c.title.key: c};
          final list = [for (final k in _shown) if (by[k] case final c?) c];
          return CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 20),
              sliver: SliverList.list(children: [
                Text(
                    app.tmdb == null
                        ? 'يحتاج TMDB، اربطه من الإعدادات'
                        : 'التعرف يشتغل وحده بالخلفية ويوكف وقت التشغيل. من هاي الصفحة يصير أسرع.${_census.on ? '' : ' هسة مطفي من السيرفر.'}',
                    style: const TextStyle(fontSize: 15, color: C.muted, height: 1.6)),
                const SizedBox(height: 16),
                Row(children: [_number(TitleKind.movie, 'الأفلام'), const SizedBox(width: 16), _number(TitleKind.series, 'المسلسلات')]),
                const SizedBox(height: 16),
                Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Btn(_census.running ? 'وكّف' : 'ابدي', app.tmdb == null ? null : () => _census.running ? _census.stop() : unawaited(_census.start()),
                      icon: _census.running ? Icons.pause_rounded : Icons.play_arrow_rounded, tone: _census.running ? Tone.quiet : Tone.red),
                  Btn('انسخ التقرير', () {
                    unawaited(Clipboard.setData(ClipboardData(text: _census.report())));
                    say(context, 'انتسخ، الصقه بالمحادثة');
                  }, icon: Icons.copy_rounded, tone: Tone.quiet),
                  if (_census.problem.isNotEmpty) Text(_census.problem, style: const TextStyle(color: C.redText)),
                ]),
                const SizedBox(height: 28),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final v in _View.values)
                    Choice(v.label, on: v == _view, onTap: () => setState(() {
                          _view = v;
                          _pick();
                        })),
                  TextButton.icon(onPressed: () => setState(_pick), icon: const Icon(Icons.refresh_rounded, size: 20), label: const Text('غيرهن')),
                ]),
                if (list.isEmpty)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(_view == _View.wrong ? 'اضغط "مو نفسه" على أي ربط غلط ويطلع هنا' : 'ماكو شي بعد. اضغط "ابدي"، وبعد دقيقة اضغط "غيرهن"',
                          textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 15))),
              ]),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
              sliver: _view == _View.unknown
                  ? SliverList.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final t = list[i].title;
                        return ListTile(
                            leading: SizedBox(width: 38, height: 56, child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Art(t.poster, cacheWidth: 120))),
                            title: Text(t.rawName.isEmpty ? t.name : t.rawName, style: const TextStyle(fontSize: 15)),
                            subtitle: Text(list[i].category, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: C.muted)));
                      })
                  : SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 330, mainAxisExtent: 350, mainAxisSpacing: 14, crossAxisSpacing: 14),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _pair(list[i])),
            ),
          ]);
        },
      ),
    );
  }
}
