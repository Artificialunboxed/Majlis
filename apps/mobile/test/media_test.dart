import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/media.dart';

class FakeMedia extends Media {
  bool cameraOn = true, left = false, fail = false;
  @override
  Future<void> camera(
      {required bool enable, required bool blur, required int avatar}) async {
    if (fail) throw StateError('device busy');
    cameraOn = enable;
  }

  @override
  Future<void> leave() async {
    left = true;
  }
}

void main() {
  test('media is restricted to private tables', () async {
    for (final mode in ['solo', 'random', 'offline']) {
      await expectLater(Media().join(mode, 'x'), throwsStateError);
    }
  });
  test(
      'privacy shutdown stops audio and camera and disconnects if shutdown fails',
      () async {
    final m = FakeMedia();
    await m.talk(true);
    await m.stopCapture(1);
    expect(m.cameraOn, false);
    expect(m.talking, false);
    m.fail = true;
    await m.stopCapture(1);
    expect(m.left, true);
  });
}
