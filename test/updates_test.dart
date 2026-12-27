import 'dart:convert';
import 'dart:io';

import 'package:absolute_cinema/state/updates.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final exe = List.generate(5000, (i) => i % 251);
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('update'));
  tearDown(() async {
    // A check started by a refused file may still be writing.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await dir.delete(recursive: true);
  });

  Updates make({String version = '0.7.0', List<int>? sent, String file = 'App-0.7.0-abc.exe', bool phone = false, void Function()? onFile}) => Updates(() {},
      enabled: true,
      phone: phone,
      current: '0.6.0',
      folder: () async => dir,
      client: MockClient((r) async {
        if (r.url.path.endsWith(phone ? 'latest-android.json' : 'latest.json')) {
          return http.Response.bytes(
              utf8.encode(jsonEncode({'version': version, 'file': file, 'sha256': '${sha256.convert(exe)}', 'size': exe.length, 'notes': 'جديد\n'})), 200);
        }
        onFile?.call();
        return http.Response.bytes(sent ?? exe, 200);
      }));

  test('versions compare by number', () {
    expect([('0.10.0', '0.9.9'), ('1.0.0', '0.99.0'), ('0.6.0', '0.6.0'), ('0.5.9', '0.6.0')].map((v) => Updates.isNewer(v.$1, v.$2)),
        [true, true, false, false]);
  });

  test('a newer version is fetched once and handed to the installer', () async {
    var fetched = 0;
    final u = make(onFile: () => fetched++);
    await u.check();
    expect((u.ready, u.notes, u.failed, u.newest), ('0.7.0', 'جديد', false, false));
    await u.check();
    // A later start finds the file already there.
    await make(onFile: () => fetched++).check();
    expect(fetched, 1);
    String? ran;
    expect(await u.install(run: (f, args) async => ran = '$f ${args.join(' ')}'), isTrue);
    expect(ran, allOf(contains('App-0.7.0-abc.exe'), contains('/UPDATE=1')));
  });

  test('a phone only hears of a version until the viewer wants it', () async {
    var fetched = 0;
    final u = make(phone: true, file: 'App-0.7.0-abc.apk', onFile: () => fetched++);
    await u.check();
    expect((u.offered, u.ready, u.size, fetched), ('0.7.0', null, 5000, 0));
    u.hush();
    await u.check();
    expect(u.hushed, isTrue, reason: 'the same version is not offered again');
    await u.check(fetch: true);
    expect((u.ready, fetched), ('0.7.0', 1));
    String? ran;
    expect(await u.install(run: (f, args) async => ran = f), isTrue);
    expect(ran, endsWith('.apk'));
  });

  test('a phone takes no file made for computers', () async {
    final u = make(phone: true);
    await u.check(fetch: true);
    expect((u.ready, u.failed), (null, true));
  });

  test('a damaged file is never offered', () async {
    final u = make(sent: [...exe]..[9] ^= 1);
    await u.check();
    expect((u.ready, u.failed), (null, true));
    expect(await u.install(run: (_, __) async => fail('must not run')), isFalse);
  });

  test('a file changed after the download does not run', () async {
    final u = make();
    await u.check();
    await dir.list(recursive: true).where((f) => f is File).cast<File>().first.then((f) => f.writeAsBytes([1, 2, 3]));
    expect(await u.install(run: (_, __) async => fail('must not run')), isFalse);
  });

  test('the same version fetches nothing, and a strange name is refused', () async {
    final u = make(version: '0.6.0', onFile: () => fail('must not fetch'));
    await u.check();
    expect((u.newest, u.ready), (true, null));
    final odd = make(file: '../evil.exe', onFile: () => fail('must not fetch'));
    await odd.check();
    expect((odd.ready, odd.failed), (null, true));
  });
}
