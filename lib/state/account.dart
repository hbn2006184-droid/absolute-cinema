import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cinema_phone/cinema_phone.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/account_client.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'app_state.dart';

enum LinkState {
  /// Shown, and nobody scanned it yet.
  offered,

  /// Scanned or waiting for an answer.
  pending,
  approved,
  denied,
  over;

  static LinkState of(Object? v) => switch (v) {
        'offered' => offered,
        'pending' => pending,
        'approved' => approved,
        'denied' => denied,
        _ => over,
      };
}

/// A square code that signs a device in, as one side holds it.
class LinkCode {
  const LinkCode({required this.id, required this.secret, this.number = '', this.invites = false});
  final String id, secret;

  /// The two digits both screens show.
  final String number;

  /// Whether scanning it signs the phone in, rather than the computer.
  final bool invites;

  /// What the picture holds. A code that asks to enter never shows its secret.
  String get text => invites ? 'absolute-cinema:join/$id/$secret' : 'absolute-cinema:enter/$id';

  static LinkCode? read(String text) {
    final m = RegExp(r'^absolute-cinema:(enter|join)/([0-9a-f-]{36})(?:/([\w-]{43}))?$').firstMatch(text.trim());
    if (m == null || (m[1] == 'join') != (m[3] != null)) return null;
    return LinkCode(id: m[2]!, secret: m[3] ?? '', invites: m[1] == 'join');
  }
}

/// A device asking to come in.
class LinkGuest {
  const LinkGuest({required this.id, required this.name, required this.number});
  factory LinkGuest.of(String id, Map<String, dynamic> j) =>
      LinkGuest(id: id, name: j['device_name'] as String, number: j['match_code'] as String);
  final String id, name, number;
}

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
  String get user => _session?.user ?? '';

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
    await _arrive(await _client.enter(email.trim(), code.replaceAll(RegExp(r'\D'), '')));
  }

  Future<void> _arrive(Session s) async {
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

  // Signing in by a square code

  static String _secret() {
    final r = Random.secure();
    return base64Url.encode([for (var i = 0; i < 32; i++) r.nextInt(256)]).replaceAll('=', '');
  }

  static String _hash(String v) => '${sha256.convert(utf8.encode(v))}';

  /// This signed-out device shows a code for a signed-in phone to scan.
  Future<LinkCode> linkAsk() async {
    final secret = _secret();
    final r = await _client.link('start', {'secret_hash': _hash(secret), 'device_name': await _deviceName(), 'platform': _platform});
    return LinkCode(id: r['id'] as String, secret: secret, number: r['match_code'] as String);
  }

  /// This signed-in device shows a code for a new phone to scan.
  Future<LinkCode> linkInvite() async {
    final key = _secret();
    final r = await _as((s) => _client.link('offer', {'secret_hash': _hash(key)}, as: s));
    return LinkCode(id: r['id'] as String, secret: key, invites: true);
  }

  /// This new phone scanned an invitation. What it held is replaced by a secret only this phone knows.
  Future<LinkCode> linkJoin(LinkCode seen) async {
    final secret = _secret();
    final r = await _client.link('join',
        {'id': seen.id, 'key': seen.secret, 'secret_hash': _hash(secret), 'device_name': await _deviceName(), 'platform': _platform});
    return LinkCode(id: seen.id, secret: secret, number: r['match_code'] as String);
  }

  /// Signs in here once the other device has agreed.
  Future<LinkState> linkClaim(LinkCode c) async {
    final r = await _client.link('claim', {'id': c.id, 'secret': c.secret});
    final state = LinkState.of(r['status']);
    if (state == LinkState.approved) await _arrive(await _client.enterByLink(r['token_hash'] as String));
    return state;
  }

  /// Who scanned the invitation, if anyone.
  Future<(LinkState, LinkGuest?)> linkLook(LinkCode c) async {
    final r = await _as((s) => _client.link('look', {'id': c.id}, as: s));
    final state = LinkState.of(r['status']);
    return (state, state == LinkState.pending ? LinkGuest.of(c.id, r) : null);
  }

  /// Which device shows the code that was scanned.
  Future<LinkGuest> linkInfo(String id) async =>
      LinkGuest.of(id, await _as((s) => _client.link('info', {'id': id}, as: s)));

  Future<void> linkAnswer(LinkGuest g, {required bool yes}) async {
    await _as((s) => _client.link(yes ? 'approve' : 'deny', {'id': g.id}, as: s));
    // It shows in the list of devices once it has come in.
    if (yes) Timer(const Duration(seconds: 6), () => unawaited(refresh()));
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

  /// Asks the server something in the viewer's name.
  Future<dynamic> ask(String name, [Map<String, Object?> args = const {}]) => _as((s) => _client.ask(s, name, args));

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

  static String get _platform => Platform.isIOS ? 'ios' : Platform.isAndroid ? 'android' : 'windows';
  static Future<String> _deviceName() async {
    // Phones only call themselves "localhost".
    if (Platform.isIOS) return 'iPhone';
    if (Platform.isAndroid) return (await CinemaPhone.name()).trim().isEmpty ? 'Android' : (await CinemaPhone.name()).trim();
    final n = Platform.localHostname.trim();
    return n.isEmpty ? 'حاسبة' : n;
  }

  Future<void> refresh() async {
    if (!signedIn) return;
    try {
      final name = await _deviceName();
      thisDevice = await _as((s) => _client.deviceSeen(s, name, _platform));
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
