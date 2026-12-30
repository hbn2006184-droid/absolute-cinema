// How many titles are recognised, and how many wrongly, when their real number is known.
// flutter test --dart-define=TMDB_KEY=... test/bench/identity_bench.dart
import 'dart:io';

import 'package:absolute_cinema/data/grouping.dart';
import 'package:absolute_cinema/data/identity.dart';
import 'package:absolute_cinema/data/models.dart';
import 'package:absolute_cinema/data/store.dart';
import 'package:absolute_cinema/data/tmdb_client.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Real = ({TitleKind kind, int id, String en, String own, String ar, String fr, String other, int? year, String poster, String language});

Title _listed(TitleKind kind, String raw, {String poster = ''}) {
  final (name, year) = cleanTitle(raw);
  return Title(kind: kind, id: 'x', key: titleKey(kind, name, year), name: name, rawName: raw, year: year, poster: poster);
}

Future<List<R>> _many<T, R>(List<T> all, Future<R> Function(T) work, {int at = 12}) async {
  final out = List<R?>.filled(all.length, null);
  var next = 0;
  await Future.wait([
    for (var i = 0; i < at; i++)
      () async {
        while (next < all.length) {
          final k = next++;
          out[k] = await work(all[k]);
        }
      }(),
  ]);
  return out.cast<R>();
}

void main() {
  test('recognising', () async {
    const key = String.fromEnvironment('TMDB_KEY');
    if (key.isEmpty) return;
    final db = TmdbClient(key, Store.memory());
    final arabic = RegExp('[ء-ي]');
    final lists = [
      for (final kind in TitleKind.values)
        for (final (language, pages) in const [('en', [1, 4, 15]), ('tr', [1, 3]), ('ar', [1, 3]), ('ko', [1]), ('hi', [1]), ('es', [1]), ('ja', [1]), ('fa', [1]), ('fr', [1])])
          for (final p in pages) (kind, language, p),
    ];
    final real = <_Real>[];
    for (final found in await _many(lists, (l) async {
      final type = l.$1 == TitleKind.movie ? 'movie' : 'tv';
      final j = await db.ask('/discover/$type', {'language': 'en', 'sort_by': 'vote_count.desc', 'with_original_language': l.$2, 'page': '${l.$3}', 'include_adult': 'false'});
      return [for (final r in (j?['results'] as List? ?? const []).cast<Map<String, dynamic>>()) (l, r)];
    })) {
      final full = await _many(found, (x) async {
        final ((kind, language, _), r) = x;
        final type = kind == TitleKind.movie ? 'movie' : 'tv';
        final whole = await db.ask('/$type/${r['id']}', const {'append_to_response': 'alternative_titles,translations'}), j = whole?['translations'] as Map<String, dynamic>?;
        final alt = whole?['alternative_titles'] as Map?;
        final ar = [
          for (final t in (j?['translations'] as List? ?? const []).cast<Map<String, dynamic>>())
            if (t['iso_639_1'] == 'ar') '${(t['data'] as Map)['title'] ?? (t['data'] as Map)['name'] ?? ''}',
        ].where(arabic.hasMatch).firstOrNull;
        final fr = [
          for (final t in (j?['translations'] as List? ?? const []).cast<Map<String, dynamic>>())
            if (t['iso_639_1'] == 'fr') '${(t['data'] as Map)['title'] ?? (t['data'] as Map)['name'] ?? ''}',
        ].firstOrNull;
        // The name in its own country, written in Latin letters: "Yakusoku no Neverland".
        final other = [
          for (final a in ((alt?['titles'] ?? alt?['results']) as List? ?? const []).cast<Map<String, dynamic>>())
            if (language == 'ja' && a['iso_3166_1'] == 'JP' && '${a['title']}'.contains(' ') && RegExp(r"^[\x20-\x7e]+$").hasMatch('${a['title']}')) '${a['title']}',
        ].firstOrNull;
        final date = '${r['release_date'] ?? r['first_air_date'] ?? ''}', own = '${r['original_title'] ?? r['original_name']}';
        return (
          kind: kind, id: r['id'] as int, en: '${r['title'] ?? r['name']}', own: own, ar: ar ?? (arabic.hasMatch(own) ? own : ''), fr: fr ?? '', other: other ?? '', //
          year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null, poster: '${r['poster_path'] ?? ''}', language: language,
        );
      });
      real.addAll(full);
    }
    print('${real.length} titles');
    final me = Recogniser(db.ask);
    final ways = <String, String Function(_Real)>{
      'English, year': (r) => '${r.en} (${r.year})',
      'English, no year': (r) => 'EN| ${r.en} FHD',
      'Arabic, year': (r) => r.ar.isEmpty ? '' : '${r.ar} (${r.year})${r.language == 'ar' ? '' : ' مترجم'}',
      'Arabic, no year': (r) => r.ar.isEmpty ? '' : '${r.kind == TitleKind.series ? 'مسلسل ' : ''}${r.ar}${r.language == 'ar' ? '' : ' مترجم'}',
      'Both names': (r) => r.ar.isEmpty || r.ar == r.own ? '' : '${r.en} - ${r.ar} ${r.year}',
      'French, no year': (r) => r.fr.replaceAll(RegExp("['’:]"), ''),
      'Romaji, no year': (r) => r.other,
      'Persian, no year': (r) => r.language == 'fa' && arabic.hasMatch(r.own) ? r.own : '',
      'Begun and ended': (r) => r.kind == TitleKind.series ? '${r.en} (${r.year}-${(r.year ?? 2000) + 4})' : '',
      'Copy after, no year': (r) => '${r.en} (Telugu)',
      'Copy after': (r) => '${r.en} ${r.year} FHD [Hin+Tamil PreDVD]',
      'File name': (r) => '${r.en.replaceAll(RegExp("[:'’,!?]"), '').replaceAll(' ', '.')}.${r.year}.720p.BluRay.x264.AAC-[YTS.MX]',
      'Year of its list, no year': (r) => '${r.en} HD',
      'Year one off': (r) => '${r.en} (${(r.year ?? 2000) + 1})',
    };
    const categories = {'en': 'ENGLISH MOVIES - أجنبي', 'tr': 'تركي', 'ar': 'أفلام عربية', 'ko': 'KOREAN', 'hi': 'هندي', 'es': 'SPANISH', 'ja': 'ANIME - أنمي', 'fa': 'IRAN - ايران', 'fr': 'MULTI SUBTITLE'};
    final out = StringBuffer();
    var allWrong = 0, all = 0;
    for (final w in ways.entries) {
      final no = w.key.endsWith('no year');
      // What else the source may tell: a category by language, a picture of TMDB's, its own page with the year.
      for (final more in [if (no && w.key.contains(RegExp('English|Arabic'))) ...['', 'category', 'poster', 'page'] else '']) {
        final pictured = more == 'poster';
        final list = real.where((r) => w.value(r).isNotEmpty && r.year != null).toList();
        final said = await _many(list, (r) => (more == 'page' ? Recogniser(db.ask, about: (_) async => Details(year: r.year)) : me).know(category: w.key.startsWith('Year of') ? 'FILMS ${r.year} - AR SUB' : more == 'category' || !w.key.contains(RegExp('English|Arabic|Both|off|ended|Copy|File|list')) ? w.key.startsWith('French') ? 'FRANCE COMEDY - كوميديا' : categories[r.language]! : '', _listed(r.kind, w.value(r), poster: pictured ? 'https://image.tmdb.org/t/p/w600_and_h900_bestv2${r.poster}' : '')));
        final right = [for (final (i, k) in said.indexed) if (k.tmdb == list[i].id) i].length, none = said.where((k) => !k.sure).length, wrong = list.length - right - none;
        all += list.length;
        allWrong += wrong;
        final line = '${w.key}${more.isEmpty ? '' : ', $more'}: ${list.length} titles, right ${(right / list.length * 100).toStringAsFixed(1)}%, not told ${(none / list.length * 100).toStringAsFixed(1)}%, wrong $wrong';
        print('::notice::$line');
        out.writeln('\n## $line');
        for (final (i, k) in said.indexed) {
          final r = list[i];
          if (k.tmdb == r.id) continue;
          out.writeln('${k.sure ? 'WRONG' : 'none '} ${r.kind.name} ${r.language} "${w.value(r)}" is ${r.id} ${r.en} ${r.year}; ${k.sure ? 'said ${k.tmdb} ${k.name} ${k.year} by ${k.how}' : '${k.how}, ${k.others} alike'}');
        }
      }
    }
    print('::notice::Wrong in all: $allWrong of $all');
    File('bench.txt').writeAsStringSync('$out');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
