import 'dart:async';

import '../data/account_client.dart';
import '../state/street.dart';
import 'hear.dart';

/// Tells the street what this player shows, and learns who came in. The viewer does nothing for it.
class Hosting {
  Hosting(this.street, {required this.now, required this.onSeats, required this.onAsked});
  final Street street;

  /// What plays at this moment, or null before it starts.
  final Future<({String item, ShowAbout about, double pos, bool playing})?> Function() now;
  final void Function(List<Viewer>) onSeats;

  /// A guest needs to hear this copy. Gives a stretch of its sound and where it begins,
  /// or null when that would disturb the film.
  final Future<(double, Heard)?> Function() onAsked;

  List<Viewer> seats = const [];
  Timer? _timer;
  bool _busy = false, _again = false, _over = false, _shown = false, _alone = false;
  bool _listening = false;

  void start() => _plan(const Duration(seconds: 3));

  /// Something changed that guests must know at once.
  void tell() {
    if (_over || !_shown || _alone) return;
    _busy ? _again = true : _plan(const Duration(milliseconds: 60));
  }

  void _plan(Duration after) {
    _timer?.cancel();
    if (!_over) _timer = Timer(after, () => unawaited(_beat()));
  }

  Future<void> _beat() async {
    if (_busy || _over) return;
    _busy = true;
    var next = const Duration(seconds: 10);
    try {
      final n = await now();
      if (_over) return;
      if (n == null) {
        next = const Duration(seconds: 2);
        return;
      }
      final r = await street.show(n.item, n.about, n.pos, n.playing);
      if (_over) return;
      _shown = true;
      // Nobody could come in: no friends, or a closed door.
      _alone = r['alone'] == true;
      final here = viewers(r['seats']);
      if (here.length != seats.length || here.any((v) => !seats.contains(v))) {
        seats = here;
        onSeats(here);
      }
      next = _alone
          ? const Duration(minutes: 2)
          : here.isEmpty
              ? const Duration(seconds: 6)
              : const Duration(milliseconds: 1500);
      if (r['ask'] == true && !_listening) {
        unawaited(_print(n.item));
      }
    } on AccountException {
      next = const Duration(seconds: 15);
    } finally {
      _busy = false;
      _plan(_again ? const Duration(milliseconds: 60) : next);
      _again = false;
    }
  }

  Future<void> _print(String item) async {
    _listening = true;
    try {
      final got = await onAsked();
      if (got != null && !_over) await street.print(item, got.$1, await printText(got.$2.sound));
      // Asked again soon when there was too little to hear yet.
      if (got == null) await Future<void>.delayed(const Duration(seconds: 4));
    } on AccountException {
      // The same.
    } finally {
      _listening = false;
    }
  }

  Future<void> close() async {
    _over = true;
    _timer?.cancel();
    if (!_shown || _alone) return;
    try {
      await street.close();
    } on AccountException {
      // It fades from the street by itself within a minute.
    }
  }
}
