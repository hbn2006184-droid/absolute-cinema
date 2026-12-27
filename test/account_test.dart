import 'dart:convert';

import 'package:absolute_cinema/data/account_client.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/xtream_client.dart';
import 'package:absolute_cinema/state/account.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:crypto/crypto.dart';
import 'package:absolute_cinema/state/prefs.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Follows the same rules as the functions on the real server.
class _Server {
  final marks = <String, Map<String, dynamic>>{};
  final subscriptions = <String, Map<String, dynamic>>{};
  int rev = 0, passes = 0, renewals = 0;
  bool down = false, revoked = false;
  String user = 'u1';
  Set<String> live = {};
  Map<String, dynamic> link = {};
  static const linkId = '0b7c1c2e-1111-4222-8333-444455556666';

  Map<String, dynamic> _pass() {
    final p = 'pass${++passes}';
    live.add(p);
    return {'access_token': p, 'refresh_token': 'r$passes', 'expires_in': 3600, 'user': {'id': user, 'email': 'a@test.invalid'}};
  }

  AccountClient get client => AccountClient(client: MockClient((r) async {
        if (down) throw http.ClientException('down');
        http.Response ok(Object? v) => http.Response.bytes(utf8.encode(jsonEncode(v)), 200);
        http.Response no(int status, String code) => http.Response(jsonEncode({'error_code': code}), status);
        final body = r.body.isEmpty ? const <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
        switch (r.url.path) {
          case '/auth/v1/otp':
            return ok({});
          case '/auth/v1/verify':
            return body['token'] == '123456' || body['token_hash'] == 'link' ? ok(_pass()) : no(403, 'otp_expired');
          case '/auth/v1/token':
            renewals++;
            return revoked ? no(400, 'refresh_token_not_found') : ok(_pass());
          case '/auth/v1/logout':
            return http.Response('', 204);
        }
        if (r.url.path == '/functions/v1/device-link') {
          String hash(Object? v) => '${sha256.convert(utf8.encode('$v'))}';
          final signedIn = live.contains(r.headers['Authorization']?.split(' ').last);
          final over = http.Response(jsonEncode({'error': 'expired'}), 410);
          switch (body['action']) {
            case 'start':
              link = {'status': 'pending', 'hash': body['secret_hash'], 'device_name': 'PC'};
              return ok({'id': linkId, 'match_code': '42'});
            case 'offer':
              if (!signedIn) return no(401, 'unauthorized');
              link = {'status': 'offered', 'hash': body['secret_hash']};
              return ok({'id': linkId});
            case 'join':
              if (link['status'] != 'offered' || link['hash'] != hash(body['key'])) return over;
              link = {'status': 'pending', 'hash': body['secret_hash'], 'device_name': 'Phone'};
              return ok({'match_code': '42'});
            case 'claim':
              if (link['hash'] != hash(body['secret']) || link['status'] == 'offered') return ok({'status': 'expired'});
              return ok({'status': link['status'], if (link['status'] == 'approved') 'token_hash': 'link'});
          }
          if (!signedIn) return no(401, 'unauthorized');
          switch (body['action']) {
            case 'look':
            case 'info':
              return ok({...link, 'match_code': '42'});
            default:
              link['status'] = body['action'] == 'approve' ? 'approved' : 'denied';
              return ok({'status': link['status']});
          }
        }
        if (!live.contains(r.headers['Authorization']?.split(' ').last)) return no(401, 'PGRST303');
        switch (r.url.path.split('/').last) {
          case 'sync_push':
            for (final i in (body['items'] as List).cast<Map<String, dynamic>>()) {
              final k = '${i['source_key']} ${i['kind']} ${i['item']}';
              if ((marks[k]?['at'] as int? ?? -1) < (i['at'] as int)) marks[k] = {...i, 'rev': ++rev};
            }
            return ok(rev);
          case 'sync_pull':
            final rows = marks.values.where((m) => (m['rev'] as int) > (body['since'] as int)).toList()
              ..sort((a, b) => (a['rev'] as int).compareTo(b['rev'] as int));
            return ok(rows.take(body['most'] as int).toList());
          case 'device_seen':
            return ok('d1');
          case 'devices':
            return ok([{'id': 'd1', 'name': 'PC', 'platform': 'windows', 'last_seen_at': '2026-12-27T10:00:00Z'}]);
          case 'subscription_list':
            return ok([for (final l in subscriptions.entries) {'source_key': l.key, 'login': l.value}]);
          case 'subscription_save':
            subscriptions[body['source_key'] as String] = body['login'] as Map<String, dynamic>;
            return http.Response('', 204);
          case 'subscription_remove':
            subscriptions.remove(body['source_key']);
            return http.Response('', 204);
          case 'delete_account':
            marks.clear();
            subscriptions.clear();
            return http.Response('', 204);
        }
        return no(404, 'x');
      }));
}

const _film = Title(kind: TitleKind.movie, id: 'm1', key: 'movie/a|b/2025', name: 'A|B', year: 2025, categoryId: '1');
const _show = Title(kind: TitleKind.series, id: 's1', key: 'series/show/2024', name: 'Show', year: 2024, categoryId: '1');

AppState _device(_Server server, {bool subscribed = true}) {
  final s = AppState(Store.memory(), accounts: server.client);
  if (subscribed) {
    s
      ..client = XtreamClient(parseLogin('sample.invalid', 'a', 'b'), client: MockClient((_) async => http.Response('', 500)))
      ..apply(const [], const {TitleKind.movie: [_film], TitleKind.series: [_show]},
          const {TitleKind.movie: [Category('1', 'x')], TitleKind.series: [Category('1', 'x')]});
  }
  addTearDown(s.cloud.close);
  return s;
}

Progress _stop(int position) => Progress(
    kind: TitleKind.series, itemId: 'e|7', titleKey: _show.key, titleId: 's1', season: 1, episode: 7,
    position: position, duration: 3000, done: false, at: DateTime.now().microsecondsSinceEpoch);

/// Two changes in the same millisecond would have no order.
Future<void> _moment() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('what a square code holds is read back, and nothing else is', () {
    const enter = LinkCode(id: _Server.linkId, secret: 'hidden', number: '42');
    expect(enter.text, isNot(contains('hidden')));
    expect((LinkCode.read(enter.text)!.id, LinkCode.read(enter.text)!.invites), (_Server.linkId, false));
    final join = LinkCode(id: _Server.linkId, secret: 'k' * 43, invites: true);
    expect((LinkCode.read(join.text)!.secret, LinkCode.read(join.text)!.invites), ('k' * 43, true));
    for (final t in ['', 'https://example.com', 'absolute-cinema:join/${_Server.linkId}', 'absolute-cinema:enter/1/../2']) {
      expect(LinkCode.read(t), isNull, reason: t);
    }
  });

  test('a phone lets a computer in', () async {
    final server = _Server();
    final phone = _device(server), pc = _device(server, subscribed: false);
    await phone.cloud.enter('a@test.invalid', '123456');
    final shown = await pc.cloud.linkAsk();
    expect(await pc.cloud.linkClaim(shown), LinkState.pending);
    final guest = await phone.cloud.linkInfo(LinkCode.read(shown.text)!.id);
    expect((guest.name, guest.number), ('PC', shown.number));
    await phone.cloud.linkAnswer(guest, yes: true);
    expect(await pc.cloud.linkClaim(shown), LinkState.approved);
    expect((pc.cloud.signedIn, pc.cloud.email), (true, 'a@test.invalid'));
  });

  test('a computer lets a new phone in, and refuses one', () async {
    final server = _Server();
    final pc = _device(server);
    await pc.cloud.enter('a@test.invalid', '123456');
    for (final yes in [false, true]) {
      final phone = _device(server, subscribed: false);
      final shown = await pc.cloud.linkInvite();
      expect((await pc.cloud.linkLook(shown)).$1, LinkState.offered);
      final joined = await phone.cloud.linkJoin(LinkCode.read(shown.text)!);
      // What the picture held is worth nothing any more.
      await expectLater(phone.cloud.linkJoin(LinkCode.read(shown.text)!), throwsA(isA<AccountException>()));
      expect(await phone.cloud.linkClaim(shown), LinkState.over);
      final (state, guest) = await pc.cloud.linkLook(shown);
      expect((state, guest!.number), (LinkState.pending, joined.number));
      await pc.cloud.linkAnswer(guest, yes: yes);
      expect(await phone.cloud.linkClaim(joined), yes ? LinkState.approved : LinkState.denied);
      expect(phone.cloud.signedIn, yes);
    }
  });

  test('marks made before the account exist on the second device, and changes go both ways', () async {
    final server = _Server();
    final a = _device(server), b = _device(server);
    a.toggleMyList(_film);
    a.store.setFavorite(a.source, 'news', true);
    a.saveProgress(_stop(600));
    a.prefs.choose(Pick.subColor, 'yellow');
    a.prefs.choose(Pick.posterSize, 'l');
    await a.setSeen(_film, true);
    a.setProfile(' Sam ', 'owl');
    await a.cloud.enter('a@test.invalid', '123 456');
    expect((a.cloud.signedIn, a.cloud.problem, a.store.hasUnsent), (true, null, false));

    await b.cloud.enter('a@test.invalid', '123456');
    // Both devices use the one pass list of the pretend server.
    expect((b.profileName, b.avatar, b.hasProfile), ('Sam', 'owl', true));
    expect(b.inMyList(_film), isTrue);
    expect(b.favorites, {'news'});
    expect(b.watchedOf(_film).all, isTrue);
    expect(b.lastProgress(_show)?.position, 600);
    expect(b.lastProgress(_show)?.itemId, 'e|7');
    expect(b.prefs.get(Pick.subColor), 'yellow');
    expect(b.prefs.get(Pick.posterSize), 'm', reason: 'belongs to one screen');
    expect(b.store.hasUnsent, isFalse, reason: 'what arrives is not sent back');

    await _moment();
    b.saveProgress(_stop(1200));
    b.toggleMyList(_film);
    await b.setSeen(_film, false);
    await b.cloud.sync();
    await a.cloud.sync();
    expect(a.lastProgress(_show)?.position, 1200);
    expect(a.inMyList(_film), isFalse, reason: 'removing travels too');
    expect(a.watchedOf(_film).all, isFalse);
  });

  test('the later change wins, whichever device speaks first', () async {
    final server = _Server();
    final a = _device(server), b = _device(server);
    await a.cloud.enter('a@test.invalid', '123456');
    await b.cloud.enter('a@test.invalid', '123456');
    a.saveProgress(_stop(100));
    await _moment();
    b.saveProgress(_stop(900));
    await b.cloud.sync();
    await a.cloud.sync();
    await b.cloud.sync();
    b.reloadPersonal();
    expect((a.lastProgress(_show)?.position, b.lastProgress(_show)?.position), (900, 900));
  });

  test('without a connection marks wait and go up later', () async {
    final server = _Server();
    final a = _device(server);
    await a.cloud.enter('a@test.invalid', '123456');
    server.down = true;
    a.toggleMyList(_film);
    await a.cloud.sync();
    expect((a.cloud.signedIn, a.cloud.problem, a.store.hasUnsent), (true, AccountProblem.offline, true));
    server.down = false;
    await a.cloud.sync();
    expect((a.cloud.problem, a.store.hasUnsent), (null, false));
    expect(server.marks.keys.where((k) => k.contains(' list ')), hasLength(1));
  });

  test('an old pass is renewed, and a removed device is signed out but keeps its library', () async {
    final server = _Server();
    final a = _device(server);
    a.toggleMyList(_film);
    await a.cloud.enter('a@test.invalid', '123456');
    server.live = {};
    await a.cloud.sync();
    expect((server.renewals, a.cloud.signedIn, a.cloud.problem), (1, true, null));
    server
      ..live = {}
      ..revoked = true;
    await a.cloud.sync();
    expect((a.cloud.signedIn, a.cloud.problem), (false, AccountProblem.signedOut));
    expect(a.inMyList(_film), isTrue);
  });

  test('another viewer on the same device does not get the first one\'s marks', () async {
    final server = _Server();
    final a = _device(server);
    a.toggleMyList(_film);
    await a.cloud.enter('a@test.invalid', '123456');
    await a.cloud.signOut();
    expect((a.inMyList(_film), a.cloud.hasPastViewer), (true, true));
    server
      ..user = 'u2'
      ..marks.clear();
    await a.cloud.enter('b@test.invalid', '123456');
    expect(a.inMyList(_film), isFalse);
    expect(server.marks.keys.where((k) => k.contains(' list ')), isEmpty);
  });

  test('a subscription goes up only when asked, and comes down on a new device', () async {
    final server = _Server();
    final a = _device(server);
    await a.cloud.enter('a@test.invalid', '123456');
    final login = a.client!.login;
    expect((server.subscriptions.length, a.cloud.shouldAsk(login)), (0, true));
    await a.cloud.saveSubscription(login);
    expect((server.subscriptions.keys.single, a.cloud.shouldAsk(login), a.cloud.isSaved(login)), (login.sourceKey, false, true));

    final b = _device(server, subscribed: false);
    addTearDown(() => b.client?.close());
    await b.cloud.enter('a@test.invalid', '123456');
    expect(b.client?.login.sourceKey, login.sourceKey);

    server.live = {};
    await a.cloud.keepHere(login);
    expect((server.subscriptions.length, a.cloud.isSaved(login), a.cloud.shouldAsk(login)), (0, false, false));
  });

  /// A source that takes one password and refuses the rest.
  XtreamClient source(XtreamLogin l) => XtreamClient(l,
      client: MockClient((r) async => r.url.queryParameters['action'] == null && l.password != 'wrong'
          ? http.Response(jsonEncode({'user_info': {'auth': 1, 'status': 'Active'}}), 200)
          : http.Response(jsonEncode({'user_info': {'auth': 0}}), 200)));

  test('changing a subscription keeps the marks and the copy in the account', () async {
    final server = _Server();
    final a = _device(server)..connect = source;
    addTearDown(() => a.client?.close());
    final first = a.client!.login;
    a.toggleMyList(_film);
    a.saveProgress(_stop(600));
    a.store.saveTitles(a.source, TitleKind.movie, const [Category('1', 'x')], const [_film]);
    await a.cloud.enter('a@test.invalid', '123456');
    await a.cloud.saveSubscription(first);

    await expectLater(a.editLogin(first, 'sample.invalid', 'a', 'wrong'), throwsA(isA<XtreamException>()));
    expect((a.client!.login.password, a.inMyList(_film)), ('b', true), reason: 'a wrong one changes nothing');

    await a.editLogin(first, 'sample.invalid', 'a2', 'c');
    final second = a.client!.login;
    await a.cloud.replaceSubscription(first, second, keep: true);
    expect((second.username, a.inMyList(_film), a.others.length), ('a2', true, 0));
    expect(a.store.progress(a.source).single.itemId, 'e|7', reason: 'the same provider, so its numbers hold');
    expect(server.subscriptions.keys, [second.sourceKey]);

    await a.editLogin(second, 'other.invalid', 'a2', 'c');
    expect(a.inMyList(_film), isTrue);
    final p = a.store.progress(a.source).single;
    expect((p.itemId, p.position, p.titleKey), ('moved:e|7', 600, _show.key));
    const same = Episode(id: '99', season: 1, number: 7, title: ''), stranger = Episode(id: 'e|7', season: 3, number: 1, title: '');
    expect((a.placeFor(_show, same)?.position, a.placeFor(_show, stranger)?.position), (600, null));
    a.saveProgress(Progress(
        kind: TitleKind.series, itemId: '99', titleKey: _show.key, titleId: 's9', season: 1, episode: 7,
        position: 700, duration: 3000, done: false, at: DateTime.now().microsecondsSinceEpoch));
    expect(a.store.progress(a.source).single.itemId, '99', reason: 'the carried place has done its work');
    await a.cloud.sync();
    expect(a.cloud.problem, isNull);
  });

  test('deleting the account empties the server and leaves the device as it was', () async {
    final server = _Server();
    final a = _device(server);
    a.toggleMyList(_film);
    await a.cloud.enter('a@test.invalid', '123456');
    await a.cloud.deleteAccount();
    expect((server.marks.length, a.cloud.signedIn, a.inMyList(_film), a.store.hasUnsent), (0, false, true, true));
    server.user = 'u3';
    await a.cloud.enter('a@test.invalid', '123456');
    expect(a.inMyList(_film), isTrue);
    expect(server.marks.keys.where((k) => k.contains(' list ')), hasLength(1));
  });

  test('the first pages come in order and only once', () {
    final s = _device(_Server(), subscribed: false);
    expect((s.welcomed, s.hasProfile, s.avatar), (false, false, 'popcorn'));
    s.welcome();
    s.profileLater();
    expect((s.welcomed, s.hasProfile), (true, true));
    expect(_device(_Server()).welcomed, isTrue, reason: 'someone with a subscription is not new');
  });

  test('a wrong code says so, and nothing is signed in', () async {
    final a = _device(_Server());
    await expectLater(a.cloud.enter('a@test.invalid', '000000'),
        throwsA(isA<AccountException>().having((e) => e.problem, 'problem', AccountProblem.badCode)));
    expect(a.cloud.signedIn, isFalse);
  });

  test('a library from before the account is noted, many marks at once', () {
    final store = Store.memory();
    for (var i = 0; i < 1000; i++) {
      store.setInMyList('source', 'movie/$i/2020', true);
    }
    var sent = 0;
    while (store.hasUnsent) {
      final batch = store.unsent();
      sent += batch.length;
      store.markSent(batch);
      if (batch.isEmpty) break;
    }
    expect(sent, 1000);
  });
}
