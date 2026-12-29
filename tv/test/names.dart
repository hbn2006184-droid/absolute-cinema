// Prints what the computer app makes of each name on stdin, for names.sh.
import 'dart:convert';
import 'dart:io';

import '../../lib/data/grouping.dart';
import '../../lib/data/models.dart';

void main() {
  for (String? l; (l = stdin.readLineSync(encoding: utf8)) != null;) {
    final s = l!;
    final (n, y) = cleanTitle(s);
    stdout.writeln(jsonEncode([qualityOf(s).index, displayName(s), normalize(s), n, y, titleKey(TitleKind.movie, n, y), loose(s)]));
  }
}
