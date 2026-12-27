import 'dart:async';

import 'package:flutter/material.dart';

import 'phone.dart';
import 'player_host.dart';
import 'widgets.dart' show Btn;

String clock(Duration d) {
  String two(int n) => '$n'.padLeft(2, '0');
  final rest = '${two(d.inSeconds % 60)}';
  return d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:$rest' : '${d.inMinutes}:$rest';
}

/// The movie controls. Holds no player, so it can be drawn on its own.
class VodChrome extends StatefulWidget {
  const VodChrome(
      {super.key,
      required this.title,
      this.subtitle = '',
      required this.playing,
      required this.position,
      required this.duration,
      required this.onPlay,
      required this.onSeek,
      required this.onBack,
      this.onNext,
      required this.top,
      required this.bottom,
      this.waiting = false});
  final String title, subtitle;
  final bool playing, waiting;
  final Duration position, duration;
  final VoidCallback onPlay, onBack;
  final VoidCallback? onNext;
  final void Function(Duration) onSeek;
  final List<Widget> top, bottom;
  @override
  State<VodChrome> createState() => _VodChromeState();
}

class _VodChromeState extends State<VodChrome> {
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
    void jump(int s) => widget.onSeek(widget.position + Duration(seconds: s));
    final phone = Phone.of(context);
    // The camera cut-out sits at one side when a phone lies down.
    final cut = MediaQuery.paddingOf(context);
    final time = TextStyle(fontWeight: FontWeight.w600, fontSize: phone ? 13 : null);
    return Stack(fit: StackFit.expand, children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: topShade,
          padding: phone
              ? EdgeInsets.fromLTRB(16 + cut.left, 10, 16 + cut.right, 24)
              : const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Row(children: [
            BarIcon(Icons.arrow_back, 'رجوع', widget.onBack, size: phone ? 42 : 48),
            const SizedBox(width: 16),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: phone ? 17 : 22, fontWeight: FontWeight.w700)),
                if (widget.subtitle.isNotEmpty)
                  Text(widget.subtitle,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 12 : 14)),
              ]),
            ),
            if (!phone) ...widget.top,
            if (phone) ...[
              for (final (i, b) in widget.bottom.indexed) ...[if (i > 0) const SizedBox(width: 6), b],
            ],
          ]),
        ),
      ),
      if (!widget.waiting)
        Center(
          // Playback runs left to right in every language, so these don't mirror.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              BarIcon(Icons.replay_10_rounded, '10 ثواني لورا', () => jump(-10), size: phone ? 50 : 62),
              SizedBox(width: phone ? 44 : 30),
              BarIcon(widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  widget.playing ? 'إيقاف' : 'تشغيل', widget.onPlay,
                  size: phone ? 66 : 86, filled: true),
              SizedBox(width: phone ? 44 : 30),
              BarIcon(Icons.forward_10_rounded, '10 ثواني لقدام', () => jump(10), size: phone ? 50 : 62),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          decoration: bottomShade,
          padding: phone
              ? EdgeInsets.fromLTRB(16 + cut.left, 24, 16 + cut.right, 6 + cut.bottom * .6)
              : const EdgeInsets.fromLTRB(24, 50, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(children: [
                SizedBox(width: 74, child: Text(clock(shown), style: time)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(trackHeight: 5, inactiveTrackColor: const Color(0x55FFFFFF)),
                    child: Slider(
                      semanticFormatterCallback: (v) => clock(Duration(milliseconds: v.round())),
                      max: total <= 0 ? 1 : total,
                      value: at,
                      onChanged: total <= 0 ? null : (v) => setState(() => _drag = v),
                      onChangeEnd: _dropped,
                    ),
                  ),
                ),
                SizedBox(
                    width: 82, child: Text('-${clock(widget.duration - shown)}', textAlign: TextAlign.end, style: time)),
              ]),
            ),
            if (!phone) const SizedBox(height: 8),
            if (phone && widget.onNext != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                    onPressed: widget.onNext,
                    icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                    label: const Text('الحلقة التالية', style: TextStyle(color: Colors.white))),
              ),
            if (!phone)
              Row(children: [
              if (widget.onNext != null)
                Btn('الحلقة التالية', widget.onNext, icon: Icons.skip_next_rounded, height: 48),
              Expanded(
                  child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: widget.bottom)),
            ]),
          ]),
        ),
      ),
    ]);
  }
}
