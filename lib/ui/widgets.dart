import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;

import '../core/theme.dart';
import '../data/letterboxd_client.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import 'logo.dart';
import 'motion.dart';
import 'open.dart';
import 'phone.dart';
import 'seen_menu.dart';


/// A network picture with a quiet stand-in while it loads or when it is missing.
class Art extends StatelessWidget {
  const Art(this.url,
      {super.key, this.label = '', this.fit = BoxFit.cover, this.cacheWidth = 400, this.align = Alignment.center});
  final String url, label;
  final BoxFit fit;
  final int cacheWidth;
  final Alignment align;

  /// Tests put pictures here instead of the network.
  static Widget? Function(String url, BoxFit fit)? testPicture;

  Widget _standIn() => fit == BoxFit.contain
      ? const SizedBox.expand()
      : ColoredBox(
          color: C.panel,
          child: LayoutBuilder(
            builder: (_, box) => Stack(children: [
              Center(child: Logo(width: (box.maxWidth * .45).clamp(20.0, 120.0), faint: true, on: C.panel)),
              if (label.isNotEmpty)
                PositionedDirectional(
                  start: 12,
                  end: 12,
                  bottom: 12,
                  child: Text(label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
            ]),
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
        frameBuilder: (_, child, frame, now) =>
            frame != null || now || fit == BoxFit.contain ? child : const ColoredBox(color: C.panel));
  }
}

enum Tone { red, quiet, danger }

/// The app's button.
class Btn extends StatelessWidget {
  const Btn(this.text, this.onTap, {super.key, this.icon, this.tone = Tone.red, this.height = 50, this.wide = false});
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final Tone tone;
  final double height;
  final bool wide;
  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: Size(wide ? double.infinity : 64, height),
      shape: Phone.of(context) ? const StadiumBorder() : null,
      padding: EdgeInsets.symmetric(horizontal: height > 46 ? 24 : 18),
      backgroundColor: tone == Tone.red ? C.red : C.raised,
      foregroundColor: tone == Tone.danger ? C.redText : Colors.white,
      textStyle: TextStyle(
          fontFamily: 'Alexandria',
          fontWeight: tone == Tone.red ? FontWeight.w700 : FontWeight.w500,
          fontSize: height > 46 ? 16 : 15),
    );
    return Lift(
      enabled: onTap != null,
      child: icon == null
          ? FilledButton(style: style, onPressed: onTap, child: Text(text))
          : FilledButton.icon(style: style, onPressed: onTap, icon: Icon(icon, size: 22), label: Text(text)),
    );
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, this.tip, this.onTap,
      {super.key, this.color = C.glass, this.size = 46, this.iconColor = Colors.white});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final Color color, iconColor;
  final double size;
  @override
  Widget build(BuildContext context) => Lift(
        radius: size,
        scale: 1.08,
        child: IconButton(
          tooltip: tip,
          style: IconButton.styleFrom(
              backgroundColor: color,
              foregroundColor: iconColor,
              padding: EdgeInsets.zero,
              minimumSize: Size.square(size),
              maximumSize: Size.square(size)),
          onPressed: onTap,
          icon: Icon(icon, size: size * .46),
        ),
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
      this.trailing,
      this.startAt = 0,
      this.inset});

  /// The card to open at.
  final int startAt;
  final String title;
  final String? subtitle;
  final double height, itemWidth;

  /// Room at the sides; the page's own when null.
  final double? inset;
  final int count;
  final IndexedWidgetBuilder item;
  final VoidCallback? onMore;
  final Widget? trailing;
  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  late final _scroll = ScrollController(
      initialScrollOffset: widget.startAt <= 1 ? 0 : (widget.startAt - 1) * (widget.itemWidth + _gap));
  late double _room, _gap, _inset;
  bool _hover = false;

  /// Room above and below for a card that pops out, with its light.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final phone = Phone.of(context);
    _room = phone ? 12 : 26;
    _gap = phone ? 11 : 18;
    _inset = widget.inset ?? padOf(context);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int way) {
    final p = _scroll.position;
    unawaited(_scroll.animateTo((p.pixels + way * p.viewportDimension * .8).clamp(0.0, p.maxScrollExtent),
        duration: motion(context, 320) + const Duration(milliseconds: 1), curve: Curves.easeOutCubic));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: _inset),
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkWell(
                    onTap: widget.onMore,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(widget.title, style: headingOf(context), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      if (widget.onMore != null && !Phone.of(context)) const Icon(Icons.chevron_right, color: C.muted),
                    ]),
                  ),
                ),
              ),
              if (widget.trailing != null) widget.trailing!,
              if (widget.onMore != null && Phone.of(context))
                InkWell(onTap: widget.onMore, child: const Icon(Icons.chevron_right_rounded, size: 26, color: C.muted)),
            ]),
          ),
          if (widget.subtitle != null)
            Padding(
              padding: EdgeInsets.fromLTRB(_inset, 2, _inset, 0),
              child: Text(widget.subtitle!, style: const TextStyle(color: C.muted, fontSize: 14)),
            ),
          MouseRegion(
            opaque: false,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: SizedBox(
              height: widget.height + 2 * _room,
              child: LayoutBuilder(builder: (context, box) {
                final overflows = widget.count * (widget.itemWidth + _gap) - _gap > box.maxWidth - 2 * _inset;
                return Stack(children: [
                  ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: _inset, vertical: _room),
                    itemCount: widget.count,
                    separatorBuilder: (_, __) => SizedBox(width: _gap),
                    itemBuilder: (c, i) => SizedBox(width: widget.itemWidth, child: widget.item(c, i)),
                  ),
                  if (_hover && overflows) ...[
                    PositionedDirectional(
                        start: 4,
                        top: widget.height / 2 + _room - 23,
                        child: RoundButton(Icons.arrow_back_ios_new, 'السابق', () => _move(-1), color: C.raised)),
                    PositionedDirectional(
                        end: 4,
                        top: widget.height / 2 + _room - 23,
                        child: RoundButton(Icons.arrow_forward_ios, 'التالي', () => _move(1), color: C.raised)),
                  ],
                ]);
              }),
            ),
          ),
        ]),
      );
}

class Tag extends StatelessWidget {
  const Tag({super.key, required this.child, this.color = const Color(0xE60A0A0C), this.small = false});
  Tag.text(String text, {super.key, this.color = C.red})
      : small = false,
        child = Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white));
  final Widget child;
  final Color color;
  final bool small;
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: small ? 6 : 9, vertical: small ? 2 : 4),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
        child: child,
      );
}

/// The mark on what was watched to the end.
class SeenMark extends StatelessWidget {
  const SeenMark({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'شفته',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              color: C.red, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: size / 14)),
          child: Icon(Icons.check_rounded, size: size * .66, color: Colors.white),
        ),
      );
}

double posterWidth(BuildContext context) {
  final phone = Phone.of(context);
  return switch (AppScope.of(context).prefs.get(Pick.posterSize)) {
    's' => phone ? 98 : 144,
    'l' => phone ? 140 : 212,
    _ => phone ? 116 : 176,
  };
}

SliverGridDelegate posterGrid(BuildContext context, double w) => Phone.of(context)
    ? SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: w + 14, childAspectRatio: 2 / 3, crossAxisSpacing: 10, mainAxisSpacing: 10)
    : SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: w + 24, childAspectRatio: 2 / 3, crossAxisSpacing: 18, mainAxisSpacing: 20);

/// Room for the large number beside a ranked poster.
double rankWidth(BuildContext context) => Phone.of(context) ? 38 : 76;

class PosterCard extends StatelessWidget {
  const PosterCard(this.title, {super.key, required this.onTap, this.rank, this.badge, this.dim = false});
  final Title title;
  final VoidCallback onTap;
  final int? rank;
  final String? badge;

  /// For titles the source doesn't have.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final watched = title.available ? s.watchedOf(title) : const Watched();
    final small = Phone.of(context);
    final edge = small ? 6.0 : 9.0;
    final part = !watched.all && watched.done > 0 && watched.total > 0;
    final card = Pop(
      label: '${title.kind.label} ${title.name}${watched.all ? '، شفته' : ''}',
      onTap: onTap,
      glow: Art(title.poster),
      onMenu: title.available ? (at) => unawaited(showTitleMenu(context, title, at)) : null,
      over: title.available
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              RoundButton(Icons.play_arrow_rounded, 'تشغيل', () => unawaited(playTitle(context, title)),
                  color: C.red, size: 50),
              const SizedBox(width: 10),
              RoundButton(s.inMyList(title) ? Icons.check_rounded : Icons.add_rounded,
                  s.inMyList(title) ? 'شيل من قائمتي' : 'أضف لقائمتي', () => s.toggleMyList(title),
                  color: C.raised, size: 50),
            ])
          : null,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: Stack(fit: StackFit.expand, children: [
          Art(title.poster, label: title.name),
          PositionedDirectional(
              top: edge,
              end: edge,
              child: Rated(title, (_, rating, imdb) => Tag(
                small: small,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.star_rounded, size: small ? 12 : 14, color: const Color(0xFFF2C230)),
                  const SizedBox(width: 3),
                  Text(rating.toStringAsFixed(1),
                      style: TextStyle(fontSize: small ? 11 : 12, fontWeight: FontWeight.w600)),
                ]),
              )),
            ),
          if (watched.all)
            PositionedDirectional(top: edge, start: edge, child: SeenMark(size: small ? 22 : 28))
          else if (badge != null && small)
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(12)),
                child: Text(badge!, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            )
          else if (badge != null)
            PositionedDirectional(top: 9, start: 9, child: Tag.text(badge!)),
          if (part)
            Align(
              alignment: Alignment.bottomCenter,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: double.infinity,
                  color: const Color(0xD90A0A0C),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text('${watched.done} من ${watched.total} حلقة',
                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                ),
                LinearProgressIndicator(
                    value: watched.done / watched.total, minHeight: 4, backgroundColor: const Color(0xFF46464C)),
              ]),
            ),
          if (!title.available)
            const PositionedDirectional(
              bottom: 9,
              start: 9,
              end: 9,
              child: Tag(child: Text('مو باشتراكك', textAlign: TextAlign.center, style: TextStyle(fontSize: 12))),
            ),
        ]),
      ),
    );
    final phone = Phone.of(context);
    final shown = dim ? Opacity(opacity: .5, child: card) : card;
    if (rank == null) return shown;
    if (phone) {
      // The number stands behind the poster, half hidden by it.
      const size = TextStyle(fontFamily: 'Alexandria', fontSize: 92, height: 1, fontWeight: FontWeight.w700);
      return Stack(clipBehavior: Clip.none, children: [
        PositionedDirectional(
          start: rank! > 9 ? -16 : -2,
          bottom: 2,
          child: Stack(children: [
            ShaderMask(
              shaderCallback: (box) => const LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A0A10), C.bright])
                  .createShader(box),
              child: Text('$rank', style: size.copyWith(color: Colors.white)),
            ),
            Text('$rank',
                style: size.copyWith(
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = 2.4
                      ..color = const Color(0xFFF6F3EF))),
          ]),
        ),
        PositionedDirectional(start: rankWidth(context), end: 0, top: 0, bottom: 0, child: shown),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      SizedBox(
        width: 72,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomCenter,
          child: Text('$rank',
              style: const TextStyle(fontSize: 112, height: .95, fontWeight: FontWeight.w700, color: C.red)),
        ),
      ),
      const SizedBox(width: 4),
      Expanded(child: shown),
    ]);
  }
}

/// Sizes of the rows that both the home page and the others show.
({double width, double height}) channelSize(BuildContext context) =>
    Phone.of(context) ? (width: 216, height: 124) : (width: 262, height: 148);
({double width, double height}) peopleSize(BuildContext context) =>
    Phone.of(context) ? (width: 86, height: 142) : (width: 124, height: 188);

/// Asks for a channel's programme once the widget stays on screen, not while scrolling past.
class GuideOf extends StatefulWidget {
  const GuideOf({super.key, required this.group, required this.builder});
  final ChannelGroup group;

  /// Gets null until the answer arrives.
  final Widget Function(BuildContext context, List<Programme>? guide) builder;
  @override
  State<GuideOf> createState() => _GuideOfState();
}

class _GuideOfState extends State<GuideOf> {
  List<Programme>? _guide;
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(GuideOf old) {
    super.didUpdateWidget(old);
    if (old.group.key != widget.group.key) {
      _guide = null;
      _ask();
    }
  }

  void _ask() {
    _settled?.cancel();
    _settled = Timer(const Duration(milliseconds: 500), () async {
      final g = widget.group;
      final list = await AppScope.read(context).guide(g);
      if (mounted && g.key == widget.group.key) setState(() => _guide = list);
    });
  }

  @override
  void dispose() {
    _settled?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _guide);
}

class ChannelLogo extends StatelessWidget {
  const ChannelLogo(this.group, {super.key, this.size = 44});
  final ChannelGroup group;
  final double size;
  @override
  Widget build(BuildContext context) {
    final none = Icon(Icons.live_tv_rounded, size: size * .6, color: C.muted);
    return SizedBox.square(
      dimension: size,
      child: group.logo.isEmpty || Art.testPicture != null
          ? none
          : Image.network(group.logo, cacheWidth: 160, fit: BoxFit.contain, errorBuilder: (_, __, ___) => none),
    );
  }
}

class ChannelTile extends StatelessWidget {
  const ChannelTile(this.group, {super.key, required this.onTap});
  final ChannelGroup group;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pop(
        label: 'قناة ${group.name}',
        onTap: onTap,
        radius: 12,
        scale: 1.05,
        child: Container(
          color: C.panel,
          padding: EdgeInsets.all(Phone.of(context) ? 12 : 16),
          child: GuideOf(
            group: group,
            builder: (context, guide) {
              final now = guide?.firstOrNull;
              final next = (guide?.length ?? 0) > 1 ? guide![1] : null;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  ChannelLogo(group, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                  Tag.text('مباشر'),
                ]),
                const Spacer(),
                if (now != null) ...[
                  Text(now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                        value: now.progress(DateTime.now()), minHeight: 4, backgroundColor: C.line),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                    next != null
                        ? 'بعده: ${next.title}'
                        : group.variants.map((v) => v.quality.label).toSet().join('  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: C.muted)),
              ]);
            },
          ),
        ),
      );
}

String timeLeft(Progress p) {
  if (p.upNext) return 'التالي: م${p.season} ح${p.episode}';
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
  Widget build(BuildContext context) => FutureBuilder<Details>(
        future: AppScope.read(context).details(title),
        builder: (context, snap) {
          final wide = snap.data?.backdrop ?? '';
          final art = Art(wide.isNotEmpty ? wide : title.poster, cacheWidth: 640, align: const Alignment(0, -.5));
          return Pop(
            label: 'كمّل ${title.name}',
            radius: 12,
            scale: 1.06,
            onTap: onTap,
            onMenu: (at) => unawaited(showTitleMenu(context, title, at)),
            glow: art,
            over: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                  padding: const EdgeInsets.all(8), child: RoundButton(Icons.close, 'شيله من هنا', onForget, size: 36)),
            ),
            child: Stack(fit: StackFit.expand, children: [
              art,
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  color: const Color(0xDB0A0A0C),
                  padding: Phone.of(context)
                      ? const EdgeInsets.fromLTRB(11, 7, 11, 10)
                      : const EdgeInsets.fromLTRB(14, 10, 14, 13),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Expanded(
                        child: Text(title.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: Phone.of(context) ? 13 : 16, fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 8),
                      Text(timeLeft(progress), style: TextStyle(fontSize: Phone.of(context) ? 11 : 13, color: const Color(0xFFD5D1CD))),
                    ]),
                    const SizedBox(height: 9),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                          value: progress.fraction, minHeight: 5, backgroundColor: const Color(0xFF46464C)),
                    ),
                  ]),
                ),
              ),
            ]),
          );
        },
      );
}

class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.size = 14});

  /// Null when it was logged without a rating.
  final double? value;
  final double size;
  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return Text('شافه', style: TextStyle(fontSize: size, color: C.muted));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.star_rounded, size: size + 4, color: const Color(0xFFF2C230)),
      const SizedBox(width: 3),
      Text('${v == v.roundToDouble() ? v.toInt() : v}',
          style: TextStyle(fontSize: size, color: const Color(0xFFF2C230), fontWeight: FontWeight.w700)),
    ]);
  }
}

/// What the viewer and their friends gave a film on Letterboxd.
class Ratings extends StatelessWidget {
  const Ratings(this.list, {super.key});
  final List<(Member, LoggedFilm)> list;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 10, runSpacing: 8, children: [
        for (final (m, f) in list.take(12))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
                color: const Color(0xE6232327),
                borderRadius: BorderRadius.circular(20),
                border: m.me ? Border.all(color: C.bright, width: 1.5) : null),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(m.me ? 'أنت' : m.shown, style: const TextStyle(fontWeight: FontWeight.w500)),
              const SizedBox(width: 8),
              Stars(f.rating, size: 15),
            ]),
          ),
      ]);
}

class PersonCard extends StatelessWidget {
  const PersonCard(this.person, {super.key, this.onTap});
  final Person person;

  /// Opens the person's page when null.
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    final size = phone ? 78.0 : 104.0;
    final art = person.photo.isEmpty
        ? const ColoredBox(color: C.raised, child: Center(child: Icon(Icons.person_rounded, size: 46, color: C.muted)))
        : Art(person.photo, cacheWidth: 200, align: const Alignment(0, -.6));
    return Column(children: [
      SizedBox.square(
        dimension: size,
        child: Pop(
          label: '${person.name}، ${person.role}',
          radius: size / 2,
          scale: 1.07,
          onTap: onTap ?? () => openPerson(context, person),
          glow: person.photo.isEmpty ? null : art,
          child: SizedBox.square(dimension: size, child: art),
        ),
      ),
      const SizedBox(height: 12),
      Text(person.name,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: phone ? 12 : 14, height: 1.35, fontWeight: FontWeight.w600)),
      if (person.role.isNotEmpty)
        Text(person.role,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 11 : 13, color: C.muted)),
    ]);
  }
}

/// A title's rating wherever one is shown: IMDb's, or the one that came with the title until that is known.
class Rated extends StatelessWidget {
  const Rated(this.title, this.builder, {super.key, this.before = 0});
  final Title title;

  /// A better rating than the title's own, for as long as IMDb's is missing.
  final double before;
  final Widget Function(BuildContext context, double rating, bool imdb) builder;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    return ListenableBuilder(
        listenable: s.imdb,
        builder: (context, _) {
          final score = s.imdb.of(title);
          final rating = score?.rating ?? (before > 0 ? before : title.rating);
          return rating > 0 ? builder(context, rating, score != null) : const SizedBox.shrink();
        });
  }
}

/// A rating out of ten as five stars and its number.
class FiveStars extends StatelessWidget {
  const FiveStars(this.rating, {super.key});
  final double rating;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'التقييم ${rating.toStringAsFixed(1)} من 10',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++)
            Icon(
                rating / 2 >= i + .75
                    ? Icons.star_rounded
                    : rating / 2 >= i + .25
                        ? Icons.star_half_rounded
                        : Icons.star_outline_rounded,
                size: 20,
                color: const Color(0xFFF2C230)),
          const SizedBox(width: 6),
          Text(rating.toStringAsFixed(1), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Rating, genre, year, length and age rating on one line.
class TitleFacts extends StatelessWidget {
  const TitleFacts({super.key, required this.title, required this.details, this.rated = true});

  /// Whether the rating stands with the rest.
  final bool rated;
  final Title title;
  final Details details;
  @override
  Widget build(BuildContext context) {
    final d = details;
    final year = d.year ?? title.year;
    final m = d.minutes;
    final facts = [
      if (d.genres.isNotEmpty) d.genres.take(2).join('، ') else if (title.genre.isNotEmpty) title.genre,
      if (year != null) '$year',
      if (m >= 60) '${m ~/ 60} س ${m % 60} د' else if (m > 0) '$m دقيقة',
      if (d.seasons.length > 1) '${d.seasons.length} مواسم',
    ];
    return Wrap(
        alignment: Phone.of(context) ? WrapAlignment.center : WrapAlignment.start,
        spacing: Phone.of(context) ? 11 : 16,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (rated)
        Rated(title, before: d.rating, (_, rating, imdb) => Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.star_rounded, size: 20, color: Color(0xFFF2C230)),
              const SizedBox(width: 4),
              Text(rating.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w700)),
              if (imdb) ...[
                const SizedBox(width: 6),
                const Text('IMDb', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFF2C230))),
              ],
            ])),
      for (final f in facts) Text(f, style: TextStyle(fontSize: Phone.of(context) ? 14 : 16, color: const Color(0xFFDDD9D5))),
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
  Widget build(BuildContext context) {
    final button = Semantics(
      selected: on,
      child: Lift(
        radius: 22,
        scale: 1.04,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: on ? C.red : const Color(0xFF232327),
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 42),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: const StadiumBorder(),
          ),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
    return tip == null ? button : Tooltip(message: tip, child: button);
  }
}

/// A choice that opens a list: "النوع: الكل".
class DropPill<V> extends StatelessWidget {
  const DropPill(
      {super.key, required this.name, required this.value, required this.options, required this.onPick, this.lit = false});
  final String name;
  final V value;
  final Map<V, String> options;
  final void Function(V) onPick;

  /// Red while it narrows the list.
  final bool lit;
  @override
  Widget build(BuildContext context) => Lift(
        radius: 10,
        scale: 1.03,
        child: PopupMenuButton<int>(
          tooltip: name,
          constraints: const BoxConstraints(maxHeight: 420, minWidth: 160),
          onSelected: (i) => onPick(options.keys.elementAt(i)),
          itemBuilder: (_) => [
            for (final (i, e) in options.entries.indexed)
              PopupMenuItem(
                  value: i,
                  child: Text(e.value, style: TextStyle(fontWeight: e.key == value ? FontWeight.w700 : FontWeight.w400))),
          ],
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: lit ? C.red : C.raised, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(lit || name.isEmpty ? options[value] ?? '' : '$name: ${options[value] ?? ''}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more_rounded, size: 20),
            ]),
          ),
        ),
      );
}

/// Shown while the first download runs, or when it failed.
class LibraryStatus extends StatelessWidget {
  const LibraryStatus({super.key, required this.state});
  final AppState state;

  Widget _step(int i, String name, int count, String unit) {
    final done = state.partsDone > i, now = state.partsDone == i;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 17),
      decoration: BoxDecoration(border: i == 2 ? null : const Border(bottom: BorderSide(color: C.raised))),
      child: Row(children: [
        Expanded(
            child: Text(name,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: now ? C.redText : (done ? C.text : C.muted)))),
        Text(done ? 'تم، $count $unit' : (now ? 'جاي يحمّل' : 'بالانتظار'),
            style: TextStyle(color: now ? C.redText : (done ? C.text : C.muted))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
        child: state.refreshing
            ? Container(
                constraints: const BoxConstraints(maxWidth: 568),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Loading(width: 104),
                  const SizedBox(height: 30),
                  const Text('دا نجهز مكتبتك', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text('أول مرة بس، وبعدها يفتح البرنامج بسرعة',
                      style: TextStyle(color: C.muted, fontSize: 16)),
                  const SizedBox(height: 24),
                  _step(0, 'القنوات', state.groups.length, 'قناة'),
                  _step(1, 'الأفلام', state.movies.titles.length, 'فلم'),
                  _step(2, 'المسلسلات', state.series.titles.length, 'مسلسل'),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                        value: (state.partsDone + .3) / 3.3, minHeight: 8, backgroundColor: C.raised, color: C.red),
                  ),
                ]),
              )
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(state.refreshError ?? 'ماكو محتوى هنا بهذا الاشتراك', style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 18),
                Btn('جرب مرة ثانية', () => unawaited(state.refresh())),
              ]),
      );
}

void say(BuildContext context, String text) => ScaffoldMessenger.maybeOf(context)
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), width: Phone.of(context) ? null : 460));

/// Lets a mouse drag rows, not only touch.
class DragScroll extends MaterialScrollBehavior {
  const DragScroll();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}
