import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/account_client.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'app_state.dart';

/// The viewer's account: signing in, and keeping this device and the others the same.
/// The app works fully without one.
class Account {
  Account(this.app, this._secure, {AccountClient? client}) : _client = client ?? AccountClient();
  final AppState app;
  final FlutterSecureStorage _secure;
  final AccountClient _client;
  static const _sessionKey = 'account_session';

  Session? _session;
  Timer? _timer;
  bool syncing = false;
  AccountProblem? problem;
  DateTime? syncedAt;
  DateTime? _triedAt;
  List<Device> devices = const [];
  String? thisDevice;

  /// The subscriptions kept in the account, by source key. Null until the account has answered.
  Set<String>? saved;

  Store get _store => app.store;
  bool get signedIn => _session != null;
  String get email => _session?.email ?? '';

  /// True when another viewer's marks are still on this device.
  bool get hasPastViewer => !signedIn && _store.syncUser != null;

  /// Reads the pass kept on this device, before the first page is chosen.
  Future<void> open() async {
    try {
      final kept = await _secure.read(key: _sessionKey);
      if (kept == null) return;
      _session = Session.fromJson(jsonDecode(kept) as Map<String, dynamic>);
    } catch (_) {
      return; // Unreadable pass: the viewer signs in again.
    }
  }

  Future<void> start() async {
    if (!signedIn) return;
    _watch();
    await sync();
    await refresh();
  }

  void _watch() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (syncing || !signedIn) return;
      final since = _triedAt == null ? const Duration(days: 1) : DateTime.now().difference(_triedAt!);
      // What is watched here goes up within seconds; what other devices did is asked for now and then.
      if (since > const Duration(seconds: 90) || (since > const Duration(seconds: 20) && _store.hasUnsent)) {
        unawaited(sync());
      }
    });
  }

  // Signing in

  Future<void> sendCode(String email) => _client.sendCode(email.trim());

  Future<void> enter(String email, String code) async {
    final s = await _client.enter(email.trim(), code.replaceAll(RegExp(r'\D'), ''));
    final past = _store.syncUser;
    if (past != null && past != s.user) {
      _store.clearMarks();
      app.marksArrived(const {'setting', 'lb'});
    }
    _store.syncUser = s.user;
    await _keep(s);
    _watch();
    await sync();
    await refresh();
    await _bringSubscriptions();
    app.changed();
  }

  Future<void> _keep(Session s) async {
    _session = s;
    await _secure.write(key: _sessionKey, value: jsonEncode(s.toJson()));
  }

  Future<void> _drop() async {
    _timer?.cancel();
    _session = null;
    devices = const [];
    thisDevice = null;
    saved = null;
    syncedAt = null;
    try {
      await _secure.delete(key: _sessionKey);
    } catch (_) {}
    app.changed();
  }

  /// Sends what is waiting, then forgets the pass. The library stays on the device.
  Future<void> signOut() async {
    await sync();
    try {
      await _as(_client.leave);
    } on AccountException {
      // Leaving works without the server too.
    }
    problem = null;
    await _drop();
  }

  Future<void> deleteAccount() async {
    await _as(_client.deleteAccount);
    _store.forgetAccount();
    await _drop();
  }

  Future<void>? _renewing;
  Future<void> _renew() => _renewing ??= () async {
        try {
          await _keep(await _client.renew(_session!));
        } finally {
          _renewing = null;
        }
      }();

  /// Runs a request with a fresh pass. A pass the server no longer takes ends the session here.
  Future<T> _as<T>(Future<T> Function(Session) work) async {
    if (_session == null) throw const AccountException(AccountProblem.signedOut);
    try {
      if (_session!.stale) await _renew();
      try {
        return await work(_session!);
      } on AccountException catch (e) {
        if (e.problem != AccountProblem.signedOut || _session == null) rethrow;
        await _renew();
        return await work(_session!);
      }
    } on AccountException catch (e) {
      if (e.problem == AccountProblem.signedOut && _session != null) {
        problem = e.problem;
        await _drop();
      }
      rethrow;
    }
  }

  // Marks

  Future<void> sync() async {
    if (syncing || !signedIn) return;
    syncing = true;
    _triedAt = DateTime.now();
    try {
      final arrived = <String>{};
      for (var more = true; more;) {
        final (items, cursor, full) = await _as((s) => _client.pull(s, _store.syncCursor));
        arrived.addAll(_store.takeIn(items));
        _store.syncCursor = cursor;
        more = full;
      }
      if (arrived.isNotEmpty) app.marksArrived(arrived);
      for (var i = 0; i < 100; i++) {
        final items = _store.unsent();
        if (items.isEmpty) break;
        // One oversized mark must not hold the others back.
        final fits = items.where((i) => i.item.length <= 600 && utf8.encode(jsonEncode(i.data)).length < 12000).toList();
        if (fits.isNotEmpty) await _as((s) => _client.push(s, fits));
        _store.markSent(items);
      }
      problem = null;
      syncedAt = DateTime.now();
    } on AccountException catch (e) {
      problem = e.problem;
    } finally {
      syncing = false;
      app.changed();
    }
  }

  // Devices and subscriptions

  static String get _platform => Platform.isIOS ? 'ios' : 'windows';
  static String get _deviceName {
    // Phones only call themselves "localhost".
    if (Platform.isIOS) return 'iPhone';
    final n = Platform.localHostname.trim();
    return n.isEmpty ? 'حاسبة' : n;
  }

  Future<void> refresh() async {
    if (!signedIn) return;
    try {
      thisDevice = await _as((s) => _client.deviceSeen(s, _deviceName, _platform));
      devices = await _as(_client.devices);
      saved = {for (final l in await _as(_client.subscriptions)) l.sourceKey};
    } on AccountException catch (e) {
      if (signedIn) problem = e.problem;
    }
    app.changed();
  }

  Future<void> removeDevice(Device d) async {
    await _as((s) => _client.removeDevice(s, d.id));
    await refresh();
  }

  bool isSaved(XtreamLogin? l) => l != null && (saved?.contains(l.sourceKey) ?? false);

  /// True when the viewer has not said yet whether this subscription goes to the account.
  bool shouldAsk(XtreamLogin? l) =>
      l != null && saved != null && !isSaved(l) && _store.setting('sub_local:${l.sourceKey}') == null;

  Future<void> saveSubscription(XtreamLogin l) async {
    await _as((s) => _client.saveSubscription(s, l));
    _store.setSetting('sub_local:${l.sourceKey}', '0');
    saved = {...?saved, l.sourceKey};
    app.changed();
  }

  /// The viewer changed the details of [old]; the copy in the account follows, when there is or should be one.
  Future<void> replaceSubscription(XtreamLogin old, XtreamLogin next, {required bool keep}) async {
    if (keep) {
      await saveSubscription(next);
      if (old.sourceKey != next.sourceKey && isSaved(old)) {
        await _as((s) => _client.removeSubscription(s, old.sourceKey));
        saved = {...?saved}..remove(old.sourceKey);
        app.changed();
      }
    } else {
      if (old.sourceKey != next.sourceKey && isSaved(old)) await keepHere(old);
      await keepHere(next);
    }
  }

  /// Keeps it on this device only, and takes it out of the account if it was there.
  Future<void> keepHere(XtreamLogin l) async {
    if (isSaved(l)) await _as((s) => _client.removeSubscription(s, l.sourceKey));
    _store.setSetting('sub_local:${l.sourceKey}', '1');
    saved = {...?saved}..remove(l.sourceKey);
    app.changed();
  }

  Future<void> _bringSubscriptions() async {
    if (!signedIn) return;
    try {
      await app.takeSubscriptions(await _as(_client.subscriptions));
    } on AccountException catch (e) {
      problem = e.problem;
    }
  }

  /// Puts a signed-in state in place for a picture, without a server.
  @visibleForTesting
  void pose(Session s, List<Device> list, Set<String> kept) {
    _session = s;
    devices = list;
    thisDevice = list.first.id;
    saved = kept;
    syncedAt = DateTime.now();
  }

  void close() => _timer?.cancel();
}
