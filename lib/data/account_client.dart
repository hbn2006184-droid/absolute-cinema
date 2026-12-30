import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'store.dart' show SyncItem;

/// What went wrong with the account, in words for the viewer.
enum AccountProblem {
  offline('ما كدرنا نوصل للسيرفر، تأكد من النت'),
  badEmail('الإيميل مو صحيح، تأكد منه'),
  badCode('الكود غلط أو خلص وقته، اطلب كود جديد'),
  tooSoon('طلبت كود قبل شوية. انتظر دقيقة وجرب مرة ثانية'),
  notSent('السيرفر ما كدر يدز الكود لهذا الإيميل'),
  signedOut('طلعت من حسابك على هذا الجهاز، ادخل مرة ثانية'),
  linkOver('الباركود خلص وقته، سوي واحد جديد'),
  server('صار خطأ بالسيرفر، جرب بعد شوية');

  const AccountProblem(this.message);
  final String message;
}

class AccountException implements Exception {
  const AccountException(this.problem);
  final AccountProblem problem;
  @override
  String toString() => 'AccountException(${problem.name})';
}

/// The pass this device holds for the account.
class Session {
  const Session({required this.access, required this.refresh, required this.until, required this.user, required this.email});
  factory Session.fromServer(Map<String, dynamic> j) {
    final u = j['user'] as Map<String, dynamic>;
    return Session(
        access: j['access_token'] as String,
        refresh: j['refresh_token'] as String,
        until: DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600)),
        user: u['id'] as String,
        email: u['email'] as String? ?? '');
  }
  factory Session.fromJson(Map<String, dynamic> j) => Session(
      access: j['access'] as String,
      refresh: j['refresh'] as String,
      until: DateTime.fromMillisecondsSinceEpoch(j['until'] as int),
      user: j['user'] as String,
      email: j['email'] as String);
  final String access, refresh, user, email;
  final DateTime until;
  bool get stale => DateTime.now().isAfter(until.subtract(const Duration(minutes: 2)));

  Map<String, dynamic> toJson() =>
      {'access': access, 'refresh': refresh, 'until': until.millisecondsSinceEpoch, 'user': user, 'email': email};
  @override
  String toString() => 'Session(hidden)';
}

class Device {
  const Device({required this.id, required this.name, required this.platform, required this.seen});
  final String id, name, platform;
  final DateTime seen;
}

/// Talks to the account server. Holds no pass itself.
class AccountClient {
  AccountClient({http.Client? client, this.base = server}) : _http = client ?? http.Client();
  final http.Client _http;
  final String base;
  static const server = 'https://xieiyjhwaojchxbamhgd.supabase.co';

  /// Made to be public: it only says which project is asked. What a viewer may read is decided on the server.
  static const _key = 'sb_publishable_XHjnecjm0lb7IYofs_CSog_Lip01lAU';

  /// For what anyone may read.
  static const open = {'apikey': _key};

  Future<dynamic> _post(String path, Object body, {Session? as}) async {
    final http.Response r;
    try {
      r = await _http
          .post(Uri.parse('$base$path'),
              headers: {
                'apikey': _key,
                'Content-Type': 'application/json',
                if (as != null) 'Authorization': 'Bearer ${as.access}',
              },
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const AccountException(AccountProblem.offline);
    }
    dynamic reply;
    try {
      reply = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      reply = null;
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return reply;
    final code = reply is Map ? '${reply['error_code'] ?? reply['code'] ?? ''}' : '';
    final said = reply is Map ? '${reply['message'] ?? reply['msg'] ?? ''}' : '';
    throw AccountException(switch (code) {
      // Whatever is wrong with a pass, the way out is signing in again.
      _ when path.startsWith('/auth/v1/token') && r.statusCode >= 400 && r.statusCode < 404 => AccountProblem.signedOut,
      _ when r.statusCode == 410 => AccountProblem.linkOver,
      'otp_expired' => AccountProblem.badCode,
      'validation_failed' || 'email_address_invalid' => AccountProblem.badEmail,
      'email_address_not_authorized' => AccountProblem.notSent,
      'over_email_send_rate_limit' || 'over_request_rate_limit' => AccountProblem.tooSoon,
      'refresh_token_not_found' || 'refresh_token_already_used' || 'session_not_found' || 'session_expired' || 'user_not_found' =>
        AccountProblem.signedOut,
      _ when r.statusCode == 429 => AccountProblem.tooSoon,
      _ when said == 'session_over' || said == 'not_signed_in' || r.statusCode == 401 => AccountProblem.signedOut,
      _ when path.startsWith('/auth/v1/otp') && r.statusCode >= 500 => AccountProblem.notSent,
      _ => AccountProblem.server,
    });
  }

  Future<void> sendCode(String email) => _post('/auth/v1/otp', {'email': email, 'create_user': true});

  Future<Session> enter(String email, String code) async =>
      Session.fromServer(await _post('/auth/v1/verify', {'type': 'email', 'email': email, 'token': code}) as Map<String, dynamic>);

  /// Trades what the server gave after an approved square code for a pass of this device's own.
  Future<Session> enterByLink(String token) async =>
      Session.fromServer(await _post('/auth/v1/verify', {'type': 'email', 'token_hash': token}) as Map<String, dynamic>);

  /// One step of signing in by a square code.
  Future<Map<String, dynamic>> link(String step, Map<String, Object?> about, {Session? as}) async =>
      await _post('/functions/v1/device-link', {'action': step, ...about}, as: as) as Map<String, dynamic>;

  Future<Session> renew(Session s) async => Session.fromServer(
      await _post('/auth/v1/token?grant_type=refresh_token', {'refresh_token': s.refresh}) as Map<String, dynamic>);

  Future<void> leave(Session s) => _post('/auth/v1/logout?scope=local', const <String, Object>{}, as: s);

  Future<dynamic> _call(Session s, String name, [Map<String, Object?> args = const {}]) => _post('/rest/v1/rpc/$name', args, as: s);

  /// Any of the server's own questions.
  Future<dynamic> ask(Session s, String name, [Map<String, Object?> args = const {}]) => _call(s, name, args);

  Future<void> push(Session s, List<SyncItem> items) =>
      _call(s, 'sync_push', {'items': [for (final i in items) i.toJson()]});

  /// Changes after [since], and how far that reads.
  Future<(List<SyncItem>, int, bool)> pull(Session s, int since) async {
    const most = 1000;
    final rows = (await _call(s, 'sync_pull', {'since': since, 'most': most}) as List).cast<Map<String, dynamic>>();
    return (
      rows.map(SyncItem.fromJson).toList(),
      rows.isEmpty ? since : (rows.last['rev'] as num).toInt(),
      rows.length == most
    );
  }

  Future<String> deviceSeen(Session s, String name, String platform) async =>
      await _call(s, 'device_seen', {'device_name': name, 'device_platform': platform}) as String;
  Future<void> removeDevice(Session s, String id) => _call(s, 'revoke_device', {'device_id': id});

  Future<List<Device>> devices(Session s) async {
    final http.Response r;
    try {
      r = await _http.get(Uri.parse('$base/rest/v1/devices?select=id,name,platform,last_seen_at&order=last_seen_at.desc'),
          headers: {'apikey': _key, 'Authorization': 'Bearer ${s.access}'}).timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const AccountException(AccountProblem.offline);
    }
    if (r.statusCode != 200) throw const AccountException(AccountProblem.server);
    return [
      for (final j in (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map<String, dynamic>>())
        Device(
            id: j['id'] as String,
            name: j['name'] as String,
            platform: j['platform'] as String,
            seen: DateTime.parse(j['last_seen_at'] as String).toLocal()),
    ];
  }

  Future<void> saveSubscription(Session s, XtreamLogin l) =>
      _call(s, 'subscription_save', {'source_key': l.sourceKey, 'login': l.toJson()});
  Future<void> removeSubscription(Session s, String source) => _call(s, 'subscription_remove', {'source_key': source});
  Future<List<XtreamLogin>> subscriptions(Session s) async => [
        for (final r in (await _call(s, 'subscription_list') as List).cast<Map<String, dynamic>>())
          XtreamLogin.fromJson(r['login'] as Map<String, dynamic>),
      ];

  Future<void> deleteAccount(Session s) => _call(s, 'delete_account');
}
