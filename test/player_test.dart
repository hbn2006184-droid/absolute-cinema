import 'package:absolute_cinema/state/tuning.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the picture is named by its width first', () {
    expect([
      pictureName(1920, 800, 23.976),
      pictureName(3840, 1600, 24),
      pictureName(1280, 720, 50),
      pictureName(1440, 1080),
      pictureName(720, 576, 25),
      pictureName(1920, 1080, 90000),
    ], ['1080p · 24', '4K · 24', '720p · 50', '1080p', '576p · 25', '1080p']);
  });
}
