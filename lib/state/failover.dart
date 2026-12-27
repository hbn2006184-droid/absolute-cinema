import '../data/models.dart';

sealed class NextStep {
  const NextStep();
}

class Reconnect extends NextStep {
  const Reconnect(this.wait);
  final Duration wait;
}

class SwitchTo extends NextStep {
  const SwitchTo(this.variant);
  final ChannelVariant variant;
}

class GiveUp extends NextStep {
  const GiveUp();
}

/// Decides what to do when a channel stops: reconnect twice, then try the other
/// qualities, lower ones first. A quality the viewer fixed is never changed.
class Failover {
  Failover(this.variants, this.current, {required this.auto}) : _tried = {current.channel.id};

  final List<ChannelVariant> variants;
  final bool auto;
  ChannelVariant current;
  final Set<String> _tried;
  int _retries = 0;
  static const waits = [Duration(seconds: 1), Duration(seconds: 4)];

  NextStep failed() {
    if (_retries < waits.length) return Reconnect(waits[_retries++]);
    final next = auto ? _untried() : null;
    if (next == null) return const GiveUp();
    current = next;
    _tried.add(next.channel.id);
    _retries = 0;
    return SwitchTo(next);
  }

  void working() {
    _retries = 0;
    _tried
      ..clear()
      ..add(current.channel.id);
  }

  ChannelVariant? _untried() {
    final at = variants.indexOf(current);
    for (final v in [...variants.skip(at + 1), ...variants.take(at)]) {
      if (!_tried.contains(v.channel.id)) return v;
    }
    return null;
  }
}

/// Automatic starts at the best quality up to [most]; anything above is used only when chosen or alone.
ChannelVariant startingVariant(List<ChannelVariant> variants, Set<String> dead, {Quality most = Quality.fhd}) {
  final alive = variants.where((v) => !dead.contains(v.channel.id)).toList();
  final pool = alive.isEmpty ? variants : alive;
  return pool.firstWhere((v) => v.quality.index <= most.index, orElse: () => pool.last);
}
