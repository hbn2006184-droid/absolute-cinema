import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/genres.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'widgets.dart';

void showPickForMe(BuildContext context) => unawaited(showDialog<void>(
    context: context, builder: (_) => const Dialog(backgroundColor: C.panel, child: PickForMe())));

/// Suggests one title at a time by mood.
class PickForMe extends StatefulWidget {
  const PickForMe({super.key});
  @override
  State<PickForMe> createState() => _PickForMeState();
}

class _PickForMeState extends State<PickForMe> {
  static const _names = {'أكشن', 'كوميدي', 'رعب', 'دراما', 'رومانسي', 'خيال علمي', 'عائلي', 'وثائقي'};
  static final _moods = <Genre?>[null, ...genres.where((g) => _names.contains(g.name))];
  final _random = Random();
  final _shown = <String>{};
  Genre? _mood;
  TitleKind _kind = TitleKind.movie;
  Title? _now;

  @override
  void initState() {
    super.initState();
    _now = _pick();
  }

  Title? _pick() {
    final s = AppScope.read(context);
    final shelf = s.shelf(_kind);
    final seen = {for (final p in s.progress) p.titleKey};
    bool fits(Title t) =>
        t.poster.isNotEmpty &&
        !seen.contains(t.key) &&
        !_shown.contains(t.key) &&
        (_mood?.matches(s.about(t)) ?? true);
    // Good ratings first; anything in the mood when those run out.
    var pool = shelf.top.where(fits).toList();
    if (pool.length < 5) pool = shelf.titles.where(fits).toList();
    if (pool.isEmpty) return null;
    final t = pool[_random.nextInt(pool.length)];
    _shown.add(t.key);
    return t;
  }

  void _change(void Function() what) => setState(() {
        what();
        _now = _pick();
      });

  @override
  Widget build(BuildContext context) {
    final t = _now;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 780),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Expanded(
                child: Text('شنو أشوف؟', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700))),
            IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in TitleKind.values) Choice(k.label, on: _kind == k, onTap: () => _change(() => _kind = k)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in _moods)
              Choice(m?.name ?? 'أي شي', on: _mood == m, onTap: () => _change(() => _mood = m)),
          ]),
          const SizedBox(height: 24),
          if (t == null)
            const Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                    child: Text('ماكو اقتراحات بهذا النوع، جرب غيره', style: TextStyle(color: C.muted))))
          else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 200,
                  height: 300,
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Art(t.poster, label: t.name))),
              const SizedBox(width: 24),
              Expanded(child: _about(context, t)),
            ]),
        ]),
      ),
    );
  }

  Widget _about(BuildContext context, Title t) => FutureBuilder<Details>(
        key: ValueKey(t.key),
        future: AppScope.read(context).details(t),
        builder: (context, d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          TitleFacts(title: t, details: d.data ?? const Details()),
          const SizedBox(height: 10),
          Text(d.data?.plot ?? '',
              maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.7)),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton(
              onPressed: () {
                final page = Navigator.of(context).context;
                Navigator.pop(context);
                openTitle(page, t);
              },
              child: const Text('هذا أريده'),
            ),
            FilledButton(style: quietButton, onPressed: () => _change(() {}), child: const Text('غيره')),
            FilledButton(
                style: quietButton,
                onPressed: () {
                  AppScope.read(context).markSeen(t);
                  _change(() {});
                },
                child: const Text('شفته')),
          ]),
        ]),
      );
}
