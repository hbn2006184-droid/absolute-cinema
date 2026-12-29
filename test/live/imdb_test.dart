// Brings the real file of IMDb, and the numbers of two real films when there is a key for TMDB.
import 'dart:io';
import 'dart:typed_data';

import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:absolute_cinema/state/app_state.dart';
import 'package:absolute_cinema/state/imdb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the real ratings', () async {
    final file = File('${Directory.systemTemp.path}/imdb.bin'), clock = Stopwatch()..start();
    final n = await Imdb.fetch(file);
    print('::notice::$n titles, ${file.lengthSync() >> 20} MB, in ${clock.elapsedMilliseconds} ms');
    expect(n, greaterThan(300000));
    const key = String.fromEnvironment('TMDB_KEY');
    if (key.isEmpty) return;
    final store = Store.memory(), s = AppState(store);
    s.tmdb = TmdbClient(key, store);
    s.imdb.pose(Int64List.view(file.readAsBytesSync().buffer));
    for (final (kind, name, year, low, high) in const [
      (TitleKind.movie, 'No Time to Die', 2021, 6.8, 7.8), (TitleKind.movie, 'Prisoners', 2013, 7.8, 8.5), (TitleKind.series, 'Breaking Bad', 2008, 9.2, 9.8)]) {
      final got = await s.imdb.ask(Title(kind: kind, id: name, key: titleKey(kind, name, year), name: name, year: year));
      print('::notice::$name: ${got?.rating} from ${got?.votes}');
      expect(got!.rating, inInclusiveRange(low, high));
    }
    for (final w in const ['based on true story', 'heist', 'revenge', 'mafia', 'serial killer', 'prison', 'spy', 'time travel', 'space', 'dystopia', 'survival', 'superhero', 'based on novel or book']) {
      expect(await s.tmdb!.keyword(w), isNotNull, reason: w);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
