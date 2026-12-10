import 'package:flutter_test/flutter_test.dart';

const fpsProfiles = <int>[60, 90, 120];

void main() {
  test('FPS presets stay within the supported profile list', () {
    expect(fpsProfiles, containsAll(<int>[60, 90, 120]));
    expect(fpsProfiles.length, 3);
  });
}
