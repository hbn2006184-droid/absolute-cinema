import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/models.dart';
import '../state/app_state.dart';

const heading = TextStyle(fontSize: 20, fontWeight: FontWeight.w600);
const pagePad = 40.0;

/// A network picture with a quiet stand-in while it loads or when it is missing.
class Art extends StatelessWidget {
  const Art(this.url,
      {super.key,
      this.label = '',
      this.fit = BoxFit.cover,
      this.cacheWidth = 400,
      this.seed,
      this.align = Alignment.center});
  final String url, label;
  final String? seed;
  final BoxFit fit;
  final int cacheWidth;
  final Alignment align;

  /// Tests put pictures here instead of the network.
  static Widget? Function(String url, BoxFit fit)? testPicture;

  Widget _standIn() => ColoredBox(
        color: fit == BoxFit.contain ? Colors.transparent : cardColor(seed ?? label),
        child: label.isEmpty
            ? null
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(label,
                      textAlign: TextAlign.center,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
              ),
      );

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _standIn();
    final t = testPicture?.call(url, fit);
    if (t != null) return t;
    return Image.network(url,
        fit: fit,
        alignment: align,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _standIn(),
        frameBuilder: (_, child, frame, now) => frame != null || now || fit == BoxFit.contain
            ? child
            : ColoredBox(color: cardColor(seed ?? label)));
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, this.tip, this.onTap, {super.key});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tip,
        style: IconButton.styleFrom(
            backgroundColor: const Color(0xCC101218), foregroundColor: C.text, fixedSize: const Size(46, 46)),
        onPressed: onTap,
        icon: Icon(icon, size: 20),
      );
}

/// A row of cards that scrolls sideways, with arrows for the mouse.
class Shelf extends StatefulWidget {
  const Shelf(
      {super.key,
      required this.title,
      this.subtitle,
      required this.height,
      required this.itemWidth,
      required this.count,
      required this.item,
      this.onMore,
      this.inset = pagePad});
  final String title;
  final String? subtitle;
  final double height, itemWidth, inset;
  final int count;
  final IndexedWidgetBuilder item;
  final VoidCallback? onMore;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final _scroll = ScrollController();
  bool _hover = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int way) {
    final p = _scroll.position;
    _scroll.animateTo((p.pixels + way * p.viewportDimension * .8).clamp(0.0, p.maxScrollExtent),
        duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 34),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.inset),
            child: InkWell(
              onTap: widget.onMore,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(widget.title, style: heading, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (widget.onMore != null) const Icon(Icons.chevron_right, color: C.muted),
              ]),
            ),
          ),
          if (widget.subtitle != null)
            Padding(
              padding: EdgeInsets.fromLTRB(widget.inset, 4, widget.inset, 0),
              child: Text(widget.subtitle!, style: const TextStyle(color: C.muted, fontSize: 13)),
            ),
          const SizedBox(height: 14),
          MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: SizedBox(
              height: widget.height,
              child: LayoutBuilder(builder: (context, box) {
                final overflows = widget.count * (widget.itemWidth + 14) > box.maxWidth - 2 * widget.inset;
                return Stack(children: [
                  ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: widget.inset),
                    itemCount: widget.count,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (c, i) => SizedBox(width: widget.itemWidth, child: widget.item(c, i)),
                  ),
                  if (_hover && overflows) ...[
                    PositionedDirectional(
                        start: 8,
                        top: widget.height / 2 - 23,
                        child: RoundButton(Icons.arrow_back_ios_new, 'السابق', () => _move(-1))),
                    PositionedDirectional(
                        end: 8,
                        top: widget.height / 2 - 23,
                        child: RoundButton(Icons.arrow_forward_ios, 'التالي', () => _move(1))),
                  ],
                ]);
              }),
            ),
          ),
        ]),
      );
}

/// Lifts slightly under the mouse and shows a ring for keyboard focus.
class Tappable extends StatefulWidget {
  const Tappable({super.key, required this.onTap, required this.child, this.radius = 14, required this.label});
  final VoidCallback onTap;
  final Widget child;
  final double radius;
  final String label;
  @override
  State<Tappable> createState() => _TappableState();
}

class _TappableState extends State<Tappable> {
  bool _on = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        child: AnimatedScale(
          scale: _on ? 1.03 : 1,
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 140),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: Stack(fit: StackFit.passthrough, children: [
              widget.child,
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: widget.onTap,
                    onHover: (v) => setState(() => _on = v),
                    onFocusChange: (v) => setState(() => _on = v),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(widget.radius),
                        border: Border.all(
                            color: _on ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.child, this.color = const Color(0xE6101218)});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: child,
      );
}

class PosterCard extends StatelessWidget {
  const PosterCard(this.title, {super.key, required this.onTap, this.rank, this.badge});
  final Title title;
  final VoidCallback onTap;
  final int? rank;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final card = Tappable(
      label: '${title.kind.label} ${title.name}',
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: Stack(fit: StackFit.expand, children: [
          Art(title.poster, label: title.name),
          if (title.rating > 0)
            PositionedDirectional(
              top: 8,
              end: 8,
              child: _Tag(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.star_rounded, size: 14, color: Color(0xFFF2C230)),
                  const SizedBox(width: 3),
                  Text(title.rating.toStringAsFixed(1),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          if (badge != null)
            PositionedDirectional(
              top: 8,
              start: 8,
              child: _Tag(
                  color: accent,
                  child: Text(badge!,
                      style: const TextStyle(color: C.onAccent, fontSize: 12, fontWeight: FontWeight.w700))),
            ),
          if (!title.available)
            const PositionedDirectional(
              bottom: 8,
              start: 8,
              end: 8,
              child: _Tag(child: Text('مو باشتراكك', textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
            ),
        ]),
      ),
    );
    if (rank == null) return card;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      SizedBox(
        width: 58,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomCenter,
          child: Text('$rank',
              style: TextStyle(
                  fontSize: 76, height: 1, fontWeight: FontWeight.w700, color: rank! <= 3 ? accent : C.raised)),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(child: card),
    ]);
  }
}

class ChannelTile extends StatelessWidget {
  const ChannelTile(this.group, {super.key, required this.onTap});
  final ChannelGroup group;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tappable(
        label: 'قناة ${group.name}',
        onTap: onTap,
        child: Container(
          color: cardColor(group.key),
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Center(
                child: group.logo.isEmpty
                    ? const Icon(Icons.live_tv, size: 34)
                    : Image.network(group.logo,
                        cacheWidth: 220, errorBuilder: (_, __, ___) => const Icon(Icons.live_tv, size: 34)),
              ),
            ),
            const SizedBox(height: 8),
            Text(group.name,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

String timeLeft(Progress p) {
  final m = p.minutesLeft;
  final left = m >= 60 ? 'باقي ${m ~/ 60} س و${m % 60} د' : 'باقي $m د';
  return p.kind == TitleKind.series ? 'م${p.season} ح${p.episode}، $left' : left;
}

class ResumeCard extends StatelessWidget {
  const ResumeCard(
      {super.key, required this.title, required this.progress, required this.onTap, required this.onForget});
  final Title title;
  final Progress progress;
  final VoidCallback onTap, onForget;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Tappable(
          label: 'كمّل ${title.name}',
          onTap: onTap,
          child: FutureBuilder<Details>(
            future: AppScope.read(context).details(title),
            builder: (context, snap) {
              final wide = snap.data?.backdrop ?? '';
              return Stack(fit: StackFit.expand, children: [
                Art(wide.isNotEmpty ? wide : title.poster,
                    seed: title.name, cacheWidth: 640, align: const Alignment(0, -.5)),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [.3, 1],
                        colors: [Color(0x00101218), Color(0xF2101218)]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(timeLeft(progress), style: const TextStyle(fontSize: 13)),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                              value: progress.fraction, minHeight: 5, backgroundColor: const Color(0x66FFFFFF)),
                        ),
                      ]),
                ),
              ]);
            },
          ),
        ),
        PositionedDirectional(
          top: 4,
          end: 4,
          child: IconButton(
              tooltip: 'شيله من هنا',
              style: IconButton.styleFrom(backgroundColor: const Color(0x99101218)),
              onPressed: onForget,
              icon: const Icon(Icons.close, size: 18)),
        ),
      ]);
}

/// Rating, genre, year, length and age rating on one line.
class TitleFacts extends StatelessWidget {
  const TitleFacts({super.key, required this.title, required this.details});
  final Title title;
  final Details details;
  @override
  Widget build(BuildContext context) {
    final d = details;
    final rating = d.rating > 0 ? d.rating : title.rating;
    final year = d.year ?? title.year;
    final m = d.minutes;
    final facts = [
      if (d.genres.isNotEmpty) d.genres.take(2).join('، ') else if (title.genre.isNotEmpty) title.genre,
      if (year != null) '$year',
      if (m >= 60) '${m ~/ 60} س ${m % 60} د' else if (m > 0) '$m دقيقة',
      if (d.seasons.length > 1) '${d.seasons.length} مواسم',
    ];
    return Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (rating > 0)
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.star_rounded, size: 19, color: Color(0xFFF2C230)),
          const SizedBox(width: 4),
          Text(rating.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      for (final f in facts) Text(f, style: const TextStyle(fontSize: 15)),
      if (d.age.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(border: Border.all(color: C.muted), borderRadius: BorderRadius.circular(6)),
          child: Text(d.age, style: const TextStyle(fontSize: 12)),
        ),
    ]);
  }
}

class Choice extends StatelessWidget {
  const Choice(this.text, {super.key, required this.on, required this.onTap, this.tip});
  final String text;
  final bool on;
  final VoidCallback onTap;
  final String? tip;
  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text(text, overflow: TextOverflow.ellipsis),
        tooltip: tip,
        selected: on,
        showCheckmark: false,
        labelStyle: TextStyle(color: on ? C.onAccent : C.text, fontFamily: 'Alexandria', fontWeight: FontWeight.w500),
        selectedColor: Theme.of(context).colorScheme.primary,
        backgroundColor: C.raised,
        side: BorderSide.none,
        onSelected: (_) => onTap(),
      );
}

final quietButton = FilledButton.styleFrom(backgroundColor: C.raised, foregroundColor: C.text);

/// Shown while the first download runs, or when it failed.
class LibraryStatus extends StatelessWidget {
  const LibraryStatus({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => Center(
        child: state.refreshing
            ? const Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(),
                SizedBox(height: 18),
                Text('دننزل مكتبتك، أول مرة تاخذ شوية', style: TextStyle(color: C.muted)),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(state.refreshError ?? 'ماكو محتوى هنا بهذا الاشتراك'),
                const SizedBox(height: 14),
                FilledButton(onPressed: state.refresh, child: const Text('جرب مرة ثانية')),
              ]),
      );
}

/// Lets a mouse drag rows, not only touch.
class DragScroll extends MaterialScrollBehavior {
  const DragScroll();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
