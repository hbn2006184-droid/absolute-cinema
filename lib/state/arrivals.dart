import 'dart:async';

import 'street.dart';

/// Says who came into the hall, rarely: those who come together share one line, whoever was away for a moment is no news,
/// and nobody is told of who left.
class Arrivals {
  Arrivals(this._say, {this.gather = const Duration(seconds: 3), this.rest = const Duration(minutes: 1)});
  final void Function(String words) _say;

  /// How long others are waited for, and how long after a line the next may come. Whoever comes back within [rest] never left.
  final Duration gather, rest;
  final _lately = <String, DateTime>{};
  final _came = <Viewer>[];
  Timer? _timer;
  DateTime _saidAt = DateTime(0);

  /// Those who sat here before the viewer came are no news.
  void start(List<Viewer> seats) {
    final at = DateTime.now();
    _sitting = {for (final v in seats) if (v.ready) v.id};
    for (final id in _sitting) {
      _lately[id] = at;
    }
  }

  /// Everyone in the hall at this moment. Those still at the door are not in it yet.
  void now(List<Viewer> seats) {
    final at = DateTime.now();
    for (final v in seats) {
      if (!v.ready) continue;
      final before = _lately[v.id];
      _lately[v.id] = at;
      if (before != null && (at.difference(before) < rest || _sitting.contains(v.id))) continue;
      _came.add(v);
    }
    _sitting = {for (final v in seats) if (v.ready) v.id};
    if (_came.isEmpty || _timer != null) return;
    final free = _saidAt.add(rest).difference(at);
    _timer = Timer(free > gather ? free : gather, _tell);
  }

  Set<String> _sitting = const {};

  void _tell() {
    _timer = null;
    final here = _came.where((v) => _sitting.contains(v.id)).toList();
    _came.clear();
    if (here.isEmpty) return;
    _saidAt = DateTime.now();
    _say(words([for (final v in here) v.name]));
  }

  static String words(List<String> names) => switch (names.length) {
        1 => '${names[0]} دخل',
        2 => '${names[0]} و${names[1]} دخلوا',
        3 => '${names[0]} و${names[1]} وواحد ثاني دخلوا',
        final n => '${names[0]} و${names[1]} و${n - 2} وياهم دخلوا',
      };

  void close() => _timer?.cancel();
}
