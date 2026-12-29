// What TMDB really knows about the two titles friends could not find in each other's source.
import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('names of a title', () async {
    const key = String.fromEnvironment('TMDB_KEY');
    if (key.isEmpty) return;
    final db = TmdbClient(key, Store.memory());
    for (final (name, year) in const [('Eşref Tek', null), ('أشرف تك', null), ('أشرف تيك', null), ('Harry Potter', 2026), ('هاري بوتر', 2026)]) {
      final id = await db.find(Title(kind: TitleKind.series, id: 'x', key: titleKey(TitleKind.series, name, year), name: name, year: year));
      print('::notice::$name: $id ${id == null ? '' : (await db.names(TitleKind.series, id)).take(14).join(' | ')}');
    }
    final names = await db.names(TitleKind.series, 1396);
    expect(names, contains('Breaking Bad'));
    expect(names.any((n) => RegExp('[ء-ي]').hasMatch(n)), isTrue);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
