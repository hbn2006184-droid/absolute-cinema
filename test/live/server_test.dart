// Asks the real account server a few things that need no account: flutter test test/live
import 'dart:convert';

import 'package:absolute_cinema/data/account_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  final client = AccountClient();
  Matcher fails(AccountProblem p) => throwsA(isA<AccountException>().having((e) => e.problem, 'problem', p));
  final nobody = Session(access: 'x.y.z', refresh: 'nothing', until: DateTime(2100), user: 'x', email: '');

  test('a wrong code is called wrong', () => expectLater(client.enter('nobody@example.com', '000000'), fails(AccountProblem.badCode)));
  test('an unknown pass is not renewed', () => expectLater(client.renew(nobody), fails(AccountProblem.signedOut)));
  test('marks are closed without a pass', () => expectLater(client.pull(nobody, 0), fails(AccountProblem.signedOut)));
  test('a square code waits for an answer, and only its maker may ask', () async {
    String hash(String v) => '${sha256.convert(utf8.encode(v))}';
    final secret = 'a' * 43;
    final made = await client.link('start', {'secret_hash': hash(secret), 'device_name': 'Check', 'platform': 'windows'});
    final id = made['id'];
    expect(made['match_code'], matches(r'^\d\d$'));
    expect(await client.link('claim', {'id': id, 'secret': secret}), {'status': 'pending'});
    expect(await client.link('claim', {'id': id, 'secret': 'b' * 43}), {'status': 'expired'});
    // It was not an invitation, so nobody can take it over.
    await expectLater(
        client.link('join', {'id': id, 'key': secret, 'secret_hash': hash('c'), 'device_name': 'Check', 'platform': 'android'}),
        fails(AccountProblem.linkOver));
    for (final step in ['info', 'look', 'approve', 'deny']) {
      await expectLater(client.link(step, {'id': id}), fails(AccountProblem.signedOut), reason: step);
    }
    await expectLater(client.link('offer', {'secret_hash': hash(secret)}), fails(AccountProblem.signedOut));
  });
  test('the signing key is closed', () async {
    final r = await http.post(Uri.parse('https://xieiyjhwaojchxbamhgd.supabase.co/functions/v1/signing'), body: '{"action":"get"}');
    expect(r.statusCode, 401);
  });
  test('subscriptions are closed without a pass', () => expectLater(client.subscriptions(nobody), fails(AccountProblem.signedOut)));
  test('the switches are read by everyone and changed by nobody', () async {
    final at = Uri.parse('${AccountClient.server}/rest/v1/app_flags?name=eq.identity&select=enabled');
    final r = await http.get(at, headers: AccountClient.open);
    expect(r.statusCode, 200);
    expect(((jsonDecode(r.body) as List).single as Map)['enabled'], isA<bool>());
    final w = await http.patch(at, headers: {...AccountClient.open, 'Content-Type': 'application/json'}, body: '{"enabled":false}');
    expect(w.statusCode, anyOf(401, 403));
  });
  test('shared findings are closed without a pass', () async {
    await expectLater(client.ask(nobody, 'identity_pull', {'after_seq': 0}), fails(AccountProblem.signedOut));
    await expectLater(client.ask(nobody, 'identity_push', {'items': '1:1'}), fails(AccountProblem.signedOut));
    for (final f in ['identity_pull', 'identity_push']) {
      final r = await http.post(Uri.parse('${AccountClient.server}/rest/v1/rpc/$f'), headers: {...AccountClient.open, 'Content-Type': 'application/json'}, body: f.endsWith('pull') ? '{"after_seq":0}' : '{"items":"1:1"}');
      expect(r.statusCode, anyOf(401, 403, 404));
    }
  });
}
