import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where this copy of the app keeps its things. A second window on the same computer has a place of its own,
/// so it can hold another account and another subscription.
abstract final class Place {
  static const flag = '--second';
  static bool second = false;

  static Future<Directory> support() async => _own(await getApplicationSupportDirectory());
  static Future<Directory> temp() async => _own(await getTemporaryDirectory());

  static Future<Directory> _own(Directory d) => (second ? Directory(p.join(d.path, 'absolute_cinema_second')) : d).create(recursive: true);

  static Future<void> openSecond() => Process.start(Platform.resolvedExecutable, const [flag], mode: ProcessStartMode.detached);
}
