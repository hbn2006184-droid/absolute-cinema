import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'motion.dart';
import 'phone.dart';

/// The phone's own screen: which way it stands and how bright it is.
abstract final class PhoneScreen {
  static const _channel = MethodChannel('absolute_cinema/screen');
  static double? _before;

  /// Upright, as every page but the players wants it.
  static Future<void> stand() async {
    if (!Phone.device) return;
    await SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  static Future<double> light() async {
    try {
      final v = await _channel.invokeMethod<double>('light') ?? .5;
      _before ??= v;
      return v;
    } on Exception {
      return .5;
    }
  }

  static Future<void> setLight(double v) async {
    try {
      await _channel.invokeMethod<void>('setLight', v);
    } on Exception {
      // The phone keeps its own light.
    }
  }

  /// Puts back the light from before the film.
  static Future<void> restoreLight() async {
    final v = _before;
    _before = null;
    if (v == null) return;
    if (!Platform.isAndroid) return setLight(v);
    try {
      // The window gives the light back to the phone.
      await _channel.invokeMethod<void>('resetLight');
    } on Exception {
      // Nothing was changed.
    }
  }
}

/// Fingers on the picture: a tap for the controls, two taps to jump, and a slide for light on the left or sound on the right.
class PhoneGestures extends StatefulWidget {
  const PhoneGestures({super.key, required this.onTap, this.onJump, required this.volume, required this.setVolume});
  final VoidCallback onTap;

  /// Null where there is nothing to jump in, as with live channels.
  final void Function(int seconds)? onJump;
  final double Function() volume;
  final void Function(double) setVolume;
  @override
  State<PhoneGestures> createState() => _PhoneGesturesState();
}

class _PhoneGesturesState extends State<PhoneGestures> {
  bool _left = false, _sliding = false;
  double _value = 0;
  int _jumped = 0;
  Timer? _clear;
  Offset _at = Offset.zero;

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }

  void _jump(double width) {
    final jump = widget.onJump;
    // The middle stays free, so a clumsy tap there does nothing surprising.
    if (jump == null || (_at.dx > width * .4 && _at.dx < width * .6)) return;
    final by = _at.dx < width / 2 ? -10 : 10;
    jump(by);
    _clear?.cancel();
    setState(() => _jumped = _jumped.sign == by.sign ? _jumped + by : by);
    _clear = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _jumped = 0);
    });
  }

  Future<void> _begin(DragStartDetails d, Size size) async {
    // Slides from the very edge belong to the phone.
    if (d.localPosition.dy < 28 || d.localPosition.dy > size.height - 28) return;
    _left = d.localPosition.dx < size.width / 2;
    final now = _left ? await PhoneScreen.light() : widget.volume() / 100;
    if (!mounted) return;
    setState(() {
      _value = now.clamp(0.0, 1.0);
      _sliding = true;
    });
  }

  void _slide(DragUpdateDetails d, double height) {
    if (!_sliding) return;
    setState(() => _value = (_value - d.delta.dy / (height * .75)).clamp(0.0, 1.0));
    _left ? unawaited(PhoneScreen.setLight(_value)) : widget.setVolume(_value * 100);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(fit: StackFit.expand, children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onDoubleTapDown: widget.onJump == null ? null : (d) => _at = d.localPosition,
              onDoubleTap: widget.onJump == null ? null : () => _jump(box.maxWidth),
              onVerticalDragStart: (d) => unawaited(_begin(d, box.biggest)),
              onVerticalDragUpdate: (d) => _slide(d, box.maxHeight),
              onVerticalDragEnd: (_) => setState(() => _sliding = false),
              onVerticalDragCancel: () => setState(() => _sliding = false),
            ),
            if (_sliding) Align(alignment: Alignment(_left ? -.86 : .86, 0), child: SlideMeter(value: _value, light: _left)),
            if (_jumped != 0)
              IgnorePointer(
                child: Align(
                  alignment: Alignment(_jumped < 0 ? -.6 : .6, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    decoration: BoxDecoration(color: const Color(0xB30A0A0C), borderRadius: BorderRadius.circular(40)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_jumped < 0 ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded, size: 26),
                      const SizedBox(width: 8),
                      Text('${_jumped.abs()} ث',
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}

/// The upright bar shown while the finger slides.
class SlideMeter extends StatelessWidget {
  const SlideMeter({super.key, required this.value, required this.light});
  final double value;
  final bool light;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: 46,
          height: 190,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: const Color(0xCC17171A), borderRadius: BorderRadius.circular(23)),
          child: Column(children: [
            Expanded(
              child: Container(
                width: 6,
                alignment: Alignment.bottomCenter,
                decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(3)),
                child: FractionallySizedBox(
                  heightFactor: value,
                  child: AnimatedContainer(
                      duration: motion(context, 60),
                      decoration: BoxDecoration(color: C.bright, borderRadius: BorderRadius.circular(3))),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Icon(
                light
                    ? Icons.brightness_6_rounded
                    : (value > 0 ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                size: 22),
          ]),
        ),
      );
}
