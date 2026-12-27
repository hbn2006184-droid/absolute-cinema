import 'dart:convert';

import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

XtreamClient client(Future<http.Response> Function(http.Request) handler) =>
    XtreamClient(parseLogin('tv.example.com:8080', 'user', 'p/ss'), client: MockClient(handler));

Matcher problem(XtreamProblem p) => throwsA(isA<XtreamException>().having((e) => e.problem, 'problem', p));

void main() {
  test('understands addresses and pasted links', () {
    expect('${parseLogin('tv.example.com:8080/', 'a', 'b').server}', 'http://tv.example.com:8080');
    final l = parseLogin('https://tv.example.com/get.php?username=me&password=secret&type=m3u', '', '');
    expect((l.username, l.password, l.server.host), ('me', 'secret', 'tv.example.com'));
    expect(() => parseLogin('ftp://x', 'a', 'b'), problem(XtreamProblem.badAddress));
    expect(() => parseLogin('', 'a', 'b'), problem(XtreamProblem.badAddress));
  });

  test('builds an escaped stream address', () {
    expect('${client((_) async => http.Response('', 200)).liveUrl('7')}',
        'http://tv.example.com:8080/live/user/p%2Fss/7.ts');
  });

  test('sign-in results', () async {
    http.Response r(Object o) => http.Response(jsonEncode(o), 200);
    await client((_) async => r({'user_info': {'auth': 1, 'status': 'Active'}})).signIn();
    await expectLater(client((_) async => r({'user_info': {'auth': 0}})).signIn(), problem(XtreamProblem.badLogin));
    await expectLater(client((_) async => r({'user_info': {'auth': '1', 'status': 'Expired'}})).signIn(),
        problem(XtreamProblem.expired));
    await expectLater(client((_) async => http.Response('<html>', 200)).signIn(), problem(XtreamProblem.badReply));
  });

  test('a network error never reveals the login', () async {
    try {
      await client((q) async => throw http.ClientException('failed', q.url)).signIn();
      fail('should throw');
    } catch (e) {
      expect('$e', isNot(contains('user')));
      expect('$e', XtreamProblem.unreachable.message);
    }
  });

  test('reads mixed field types', () {
    final c = parseChannels('[{"stream_id":5,"name":" A ","category_id":"2","stream_icon":null},{"name":"no id"}]');
    expect((c.length, c.single.id, c.single.name, c.single.logo), (1, '5', 'A', ''));
  });

  test('reads the guide', () {
    final p = parseProgrammes(jsonEncode({
      'epg_listings': [
        {'title': base64.encode(utf8.encode('نشرة')), 'start_timestamp': '100', 'stop_timestamp': 200},
        {'title': 'x'},
      ]
    }));
    expect(p.single.title, 'نشرة');
    expect(p.single.progress(DateTime.fromMillisecondsSinceEpoch(150000)), .5);
  });

  test('login hides itself when printed', () {
    expect('${XtreamLogin(server: Uri.parse('http://h'), username: 'u', password: 'secret')}', isNot(contains('secret')));
  });
}
