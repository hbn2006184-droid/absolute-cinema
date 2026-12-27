import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'player_host.dart';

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
    const time = TextStyle(fontWeight: FontWeight.w600);
    return Stack(fit: StackFit.expand, children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          decoration: topShade,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          child: Row(children: [
            BarIcon(Icons.arrow_back, 'رجوع', widget.onBack),
            const SizedBox(width: 16),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                if (widget.subtitle.isNotEmpty)
                  Text(widget.subtitle,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
              ]),
            ),
            ...widget.top,
          ]),
        ),
      ),
      if (!widget.waiting)
        Center(
          // Playback runs left to right in every language, so these don't mirror.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              BarIcon(Icons.replay_10_rounded, '10 ثواني لورا', () => jump(-10), size: 62),
              const SizedBox(width: 30),
              BarIcon(widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  widget.playing ? 'إيقاف' : 'تشغيل', widget.onPlay,
                  size: 86, filled: true),
              const SizedBox(width: 30),
              BarIcon(Icons.forward_10_rounded, '10 ثواني لقدام', () => jump(10), size: 62),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          decoration: bottomShade,
          padding: const EdgeInsets.fromLTRB(24, 50, 24, 20),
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
            const SizedBox(height: 8),
            Row(children: [
              if (widget.onNext != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: C.text, foregroundColor: C.bg, minimumSize: const Size(0, 48)),
                  onPressed: widget.onNext,
                  icon: const Icon(Icons.skip_next_rounded),
                  label: const Text('الحلقة التالية'),
                ),
              Expanded(
                  child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: widget.bottom)),
            ]),
          ]),
        ),
      ),
    ]);
  }
}
