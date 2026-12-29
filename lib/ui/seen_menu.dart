import 'package:flutter/material.dart' hide Title;

import '../data/models.dart';
import '../state/app_state.dart';
import 'open.dart';
import 'tips.dart';

Future<T?> menuAt<T>(BuildContext context, Offset at, List<PopupMenuEntry<T>> items) {
  final screen = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final p = screen.globalToLocal(at);
  return showMenu<T>(
      context: context,
      position: RelativeRect.fromLTRB(p.dx, p.dy, screen.size.width - p.dx, screen.size.height - p.dy),
      items: items);
}

PopupMenuItem<int> _item(int v, IconData icon, String text) => PopupMenuItem(
    value: v, child: Row(children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(text)]));

/// Right click on a movie or series.
Future<void> showTitleMenu(BuildContext context, Title t, Offset at) async {
  final s = AppScope.read(context);
  final w = s.watchedOf(t);
  final series = t.kind == TitleKind.series;
  final picked = await menuAt<int>(context, at, [
    _item(0, Icons.play_arrow_rounded, 'تشغيل'),
    if (!w.all) _item(1, Icons.check_rounded, series ? 'شفته كله' : 'شفته'),
    if (w.done > 0 || w.all) _item(2, Icons.remove_done_rounded, 'ما شفته'),
    _item(3, s.inMyList(t) ? Icons.playlist_remove_rounded : Icons.playlist_add_rounded,
        s.inMyList(t) ? 'شيل من قائمتي' : 'أضف لقائمتي'),
    _item(5, Icons.send_rounded, 'رشّحه لصديق'),
    _item(4, Icons.info_outline_rounded, 'التفاصيل'),
  ]);
  if (!context.mounted) return;
  switch (picked) {
    case 0:
      await playTitle(context, t);
    case 1:
      await s.setSeen(t, true);
    case 2:
      await s.setSeen(t, false);
    case 3:
      s.toggleMyList(t);
    case 4:
      openTitle(context, t);
    case 5:
      showTip(context, t);
  }
}

/// Right click on an episode.
Future<void> showEpisodeMenu(BuildContext context, Title t, List<Episode> all, Episode e, Offset at) async {
  final s = AppScope.read(context);
  final seen = s.episodeSeen(t, e);
  final picked = await menuAt<int>(context, at, [
    seen ? _item(1, Icons.remove_done_rounded, 'ما شفتها') : _item(0, Icons.check_rounded, 'شفتها'),
    _item(2, Icons.done_all_rounded, 'شفت كل اللي قبلها وهي'),
  ]);
  switch (picked) {
    case 0 || 1:
      s.setEpisodesSeen(t, all, [e], picked == 0);
    case 2:
      s.setEpisodesSeen(t, all, all.take(all.indexOf(e) + 1), true);
  }
}
