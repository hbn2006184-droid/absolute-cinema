import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'motion.dart';
import 'phone.dart';
import 'player_host.dart';

String clock(Duration d) {
  String two(int n) => '$n'.padLeft(2, '0');
  final rest = two(d.inSeconds % 60);
  return d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:$rest' : '${d.inMinutes}:$rest';
}

/// Darker, for pictures and small words over a bright film.
const _panelShade = BoxDecoration(
    gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        stops: [0, .7, 1],
        colors: [Color(0xFA0A0A0C), Color(0xCC0A0A0C), Color(0x000A0A0C)]));

/// One of the words under the bar.
class PlayerTab {
  const PlayerTab(this.label, this.onTap, {this.icon, this.on = false});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  /// Whether its panel is open.
  final bool on;
}

/// Everything around the picture, for films, episodes and channels. Holds no player, so it can be drawn on its own.
class PlayerChrome extends StatelessWidget {
  const PlayerChrome(
      {super.key,
      required this.name,
      required this.onBack,
      required this.bar,
      this.badge = '',
      this.corner = const [],
      this.centre = const [],
      this.tools = const [],
      this.tabs = const [],
      this.panel});

  /// What is playing: its logo or its name, above the bar.
  final Widget name;
  final VoidCallback onBack;
  final Widget? bar;

  /// The picture's size and frames, such as "1080p · 25".
  final String badge;
  final List<Widget> corner, centre, tools;
  final List<PlayerTab> tabs;

  /// Opens under the words and pushes the rest up.
  final Widget? panel;

  @override
  Widget build(BuildContext context) {
    final phone = Phone.of(context);
    // The camera cut-out sits at one side when a phone lies down.
    final cut = MediaQuery.paddingOf(context);
    final side = phone ? 18.0 : 32.0;
    final sides = EdgeInsets.only(left: side + cut.left, right: side + cut.right);
    final roomy = MediaQuery.sizeOf(context).height > 860;
    return Stack(fit: StackFit.expand, children: [
      Align(
        alignment: Alignment.topCenter,
        child: Container(
          decoration: topShade,
          padding: sides + EdgeInsets.only(top: phone ? 10 : 20, bottom: phone ? 24 : 48),
          child: Row(children: [
            BarIcon(Icons.arrow_back, 'رجوع', onBack, size: phone ? 42 : 48),
            if (badge.isNotEmpty) ...[
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: C.glass, borderRadius: BorderRadius.circular(20)),
                child: Text(badge,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ],
            const Spacer(),
            ...corner,
          ]),
        ),
      ),
      if (centre.isNotEmpty && (panel == null || (roomy && !phone)))
        Center(
          // Playback runs left to right in every language, so these don't mirror.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, c) in centre.indexed) ...[if (i > 0) SizedBox(width: phone ? 40 : 34), c],
            ]),
          ),
        ),
      Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          decoration: panel == null ? bottomShade : _panelShade,
          padding: EdgeInsets.only(top: phone ? 24 : 70, bottom: phone ? 4 + cut.bottom * .6 : 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!phone || panel == null)
              Padding(
                padding: sides,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: name),
                  SizedBox(width: phone ? 12 : 24),
                  for (final (i, t) in tools.indexed) ...[if (i > 0) SizedBox(width: phone ? 2 : 8), t],
                ]),
              ),
            if (bar != null) Padding(padding: sides, child: bar)
            else SizedBox(height: phone ? 8 : 14),
            Padding(
              padding: sides,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [for (final t in tabs) _word(context, t, phone)]),
              ),
            ),
            AnimatedSize(
              duration: motion(context, 180) + const Duration(milliseconds: 1),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: panel == null
                  ? const SizedBox(width: double.infinity)
                  : SizedBox(height: phone ? 176 : 236, child: Padding(padding: const EdgeInsets.only(top: 8), child: panel)),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _word(BuildContext context, PlayerTab t, bool phone) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: Semantics(
          selected: t.on,
          child: TextButton(
            onPressed: t.onTap,
            style: TextButton.styleFrom(
              backgroundColor: t.on ? const Color(0x33FFFFFF) : Colors.transparent,
              foregroundColor: Colors.white,
              minimumSize: Size(48, phone ? 38 : 44),
              padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 16),
              shape: const StadiumBorder(),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (t.icon != null) ...[Icon(t.icon, size: 22), const SizedBox(width: 6)],
              Text(t.label,
                  style: TextStyle(fontFamily: 'Alexandria', fontSize: phone ? 14 : 16, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

/// The film's own bar, with the time passed and the time left at its ends.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.position, required this.duration, required this.onSeek});
  final Duration position, duration;
  final void Function(Duration) onSeek;
  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  void _dropped(double v) {
    widget.onSeek(Duration(milliseconds: v.round()));
    // Hold the handle until the player reports the new place.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _drag = null);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.duration.inMilliseconds.toDouble();
    final at = (_drag ?? widget.position.inMilliseconds.toDouble()).clamp(0.0, total <= 0 ? 0.0 : total);
    final shown = Duration(milliseconds: at.round());
    final time = TextStyle(fontWeight: FontWeight.w600, fontSize: Phone.of(context) ? 13 : 15);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(children: [
        ConstrainedBox(constraints: const BoxConstraints(minWidth: 56), child: Text(clock(shown), style: time)),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                inactiveTrackColor: const Color(0x4DFFFFFF),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 18)),
            child: Slider(
              semanticFormatterCallback: (v) => clock(Duration(milliseconds: v.round())),
              max: total <= 0 ? 1 : total,
              value: at,
              onChanged: total <= 0 ? null : (v) => setState(() => _drag = v),
              onChangeEnd: _dropped,
            ),
          ),
        ),
        ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text('-${clock(widget.duration - shown)}', textAlign: TextAlign.end, style: time)),
      ]),
    );
  }
}

/// How far the programme on a channel has come.
class ProgrammeBar extends StatelessWidget {
  const ProgrammeBar({super.key, required this.start, required this.end, required this.done});
  final DateTime start, end;
  final double done;
  @override
  Widget build(BuildContext context) {
    final time = TextStyle(fontWeight: FontWeight.w600, fontSize: Phone.of(context) ? 13 : 15);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Text(clockOf(start), style: time),
          const SizedBox(width: 16),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: done, minHeight: 4, backgroundColor: const Color(0x4DFFFFFF)),
            ),
          ),
          const SizedBox(width: 16),
          Text(clockOf(end), style: time),
        ]),
      ),
    );
  }
}

String clockOf(DateTime t) => '${t.hour}:${'${t.minute}'.padLeft(2, '0')}';
