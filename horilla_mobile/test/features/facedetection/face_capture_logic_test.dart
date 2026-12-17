/// The pure decisions inside the live check, pulled out of the camera and
/// detector plumbing so they can be tested without either -- `camera`'s
/// `CameraImage` only has private constructors, so a fake frame cannot be built.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:horilla_mobile/features/facedetection/ui/face_capture_screen.dart';

void main() {
  group('isSupportedCameraFrame', () {
    test('Android NV21, one plane -- supported', () {
      expect(
        isSupportedCameraFrame(
          formatRawValue: InputImageFormat.nv21.rawValue,
          planeCount: 1,
          isAndroid: true,
        ),
        isTrue,
      );
    });

    test('iOS BGRA8888, one plane -- supported', () {
      expect(
        isSupportedCameraFrame(
          formatRawValue: InputImageFormat.bgra8888.rawValue,
          planeCount: 1,
          isAndroid: false,
        ),
        isTrue,
      );
    });

    test('multi-plane YUV on Android is not supported', () {
      expect(
        isSupportedCameraFrame(
          formatRawValue: InputImageFormat.yv12.rawValue,
          planeCount: 3,
          isAndroid: true,
        ),
        isFalse,
      );
    });

    test('the wrong single-plane format for the platform is rejected', () {
      expect(
        isSupportedCameraFrame(
          formatRawValue: InputImageFormat.bgra8888.rawValue,
          planeCount: 1,
          isAndroid: true,
        ),
        isFalse,
      );
      expect(
        isSupportedCameraFrame(
          formatRawValue: InputImageFormat.nv21.rawValue,
          planeCount: 1,
          isAndroid: false,
        ),
        isFalse,
      );
    });

    test('an unknown format is rejected', () {
      expect(
        isSupportedCameraFrame(
          formatRawValue: null,
          planeCount: 1,
          isAndroid: true,
        ),
        isFalse,
      );
    });
  });

  group('LiveCheck', () {
    LiveAction feed(LiveCheck check, int count, {int faces = 1, double? yaw}) {
      var last = LiveAction.none;
      for (var i = 0; i < count; i++) {
        last = check.record(faceCount: faces, yaw: yaw);
        if (last != LiveAction.none) return last;
      }
      return last;
    }

    test('a steady, straight face takes the first photo after a run', () {
      final check = LiveCheck();
      expect(feed(check, 4, yaw: 3), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 3), LiveAction.captureNeutral);
      expect(check.turning, isTrue);
    });

    test('a face that looks away resets the run', () {
      final check = LiveCheck();
      feed(check, 4, yaw: 3);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(feed(check, 4, yaw: 3), LiveAction.none);
    });

    test('no face, or two, never counts', () {
      final check = LiveCheck();
      feed(check, 4, yaw: 3);
      expect(check.record(faceCount: 0), LiveAction.none);
      expect(check.record(faceCount: 2, yaw: 3), LiveAction.none);
      expect(feed(check, 4, yaw: 3), LiveAction.none);
    });

    test('after the first photo, a head turn takes the second', () {
      final check = LiveCheck();
      feed(check, 5, yaw: 0);
      // still straight: nothing yet
      expect(feed(check, 5, yaw: 4), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 28), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -30), LiveAction.captureTurned);
    });

    test('a half-hearted turn does not count', () {
      final check = LiveCheck();
      feed(check, 5, yaw: 0);
      expect(feed(check, 10, yaw: 15), LiveAction.none);
    });
  });

  group('LiveCheck progress', () {
    test('fills as the hold goes on, then starts again for the turn', () {
      final check = LiveCheck();
      expect(check.step, 1);
      expect(check.progress, 0);
      check.record(faceCount: 1, yaw: 0);
      check.record(faceCount: 1, yaw: 0);
      expect(check.progress, closeTo(0.4, 0.001));
      for (var i = 0; i < 3; i++) {
        check.record(faceCount: 1, yaw: 0);
      }
      expect(check.step, 2);
      expect(check.progress, 0);
    });

    test('a badly framed face does not count towards the hold', () {
      final check = LiveCheck();
      for (var i = 0; i < 10; i++) {
        expect(
          check.record(faceCount: 1, yaw: 0, positioned: false),
          LiveAction.none,
        );
      }
      expect(check.progress, 0);
    });

    test('taking the first photo by hand moves on to the turn', () {
      final check = LiveCheck()..neutralTaken();
      expect(check.turning, isTrue);
      expect(check.step, 2);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.captureTurned);
    });
  });

  group('faceGuide', () {
    FaceGuide guide(
      int faces, {
      double size = 0.5,
      double x = 0.5,
      double y = 0.5,
    }) => faceGuide(faceCount: faces, sizeRatio: size, centerX: x, centerY: y);

    test('no face and several faces are named', () {
      expect(guide(0), FaceGuide.noFace);
      expect(guide(2), FaceGuide.manyFaces);
    });

    test('too small, too big, off to a side, and just right', () {
      expect(guide(1, size: 0.15), FaceGuide.tooFar);
      expect(guide(1, size: 0.85), FaceGuide.tooClose);
      expect(guide(1, x: 0.8), FaceGuide.offCenter);
      expect(guide(1, y: 0.1), FaceGuide.offCenter);
      expect(guide(1), FaceGuide.good);
    });
  });

  group('liveMessage', () {
    test('tells the person what to fix first', () {
      expect(
        liveMessage(guide: FaceGuide.tooFar, turning: false),
        'Move Closer.',
      );
      expect(
        liveMessage(guide: FaceGuide.tooClose, turning: false),
        'Move Back A Little.',
      );
      expect(
        liveMessage(guide: FaceGuide.noFace, turning: true),
        contains('No Face'),
      );
    });

    test('asks for a straight look, then a turn, then to hold', () {
      expect(
        liveMessage(guide: FaceGuide.good, turning: false, yaw: 20),
        'Look Straight At The Camera.',
      );
      expect(
        liveMessage(guide: FaceGuide.good, turning: false, yaw: 2),
        contains('Hold Still'),
      );
      expect(
        liveMessage(guide: FaceGuide.good, turning: true, yaw: 2),
        contains('Turn Your Head'),
      );
      expect(
        liveMessage(guide: FaceGuide.good, turning: true, yaw: 15),
        contains('Keep Turning'),
      );
      expect(
        liveMessage(guide: FaceGuide.good, turning: true, yaw: -30),
        contains('Hold It There'),
      );
    });

    test('framing no longer matters once the head turn is asked for', () {
      expect(
        liveMessage(guide: FaceGuide.tooClose, turning: true, yaw: 2),
        contains('Turn Your Head'),
      );
    });
  });

  group('LiveCheck with three photos', () {
    LiveCheck threeStep() => LiveCheck(steps: 3);

    void straight(LiveCheck check) {
      for (var i = 0; i < 5; i++) {
        check.record(faceCount: 1, yaw: 0);
      }
    }

    test('goes straight, then one side, then the opposite side', () {
      final check = threeStep();
      straight(check);
      expect(check.step, 2);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.captureTurned);
      expect(check.step, 3);
      expect(check.otherSide, isTrue);
      expect(check.record(faceCount: 1, yaw: -30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -30), LiveAction.captureOther);
    });

    test('turning the same way again does not count as the other side', () {
      final check = threeStep();
      straight(check);
      check.record(faceCount: 1, yaw: -30);
      check.record(faceCount: 1, yaw: -30);
      for (var i = 0; i < 6; i++) {
        expect(check.record(faceCount: 1, yaw: -32), LiveAction.none);
      }
      expect(check.progress, 0);
    });

    test('a first turn taken by hand moves on to the other side', () {
      final check = threeStep()..neutralTaken();
      check.turnTaken(28);
      expect(check.step, 3);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -30), LiveAction.captureOther);
    });

    test('with no angle known, either side is accepted for the third pose', () {
      final check = threeStep()..neutralTaken();
      check.turnTaken();
      check.record(faceCount: 1, yaw: 30);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.captureOther);
    });

    test('overall progress spans all three steps', () {
      final check = threeStep();
      expect(check.overall, 0);
      check.neutralTaken();
      expect(check.overall, closeTo(1 / 3, 0.001));
      check.turnTaken(20);
      expect(check.overall, closeTo(2 / 3, 0.001));
    });

    test('a two-photo check never asks for a third', () {
      final check = LiveCheck()..neutralTaken();
      check.turnTaken(20);
      expect(check.step, 2);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.captureTurned);
    });

    test('the prompt names the other side', () {
      expect(
        liveMessage(
          guide: FaceGuide.good,
          turning: true,
          otherSide: true,
          yaw: 2,
        ),
        contains('Other Side'),
      );
    });

    test('a turn is measured from where the straight photo was taken', () {
      final check = threeStep();
      for (var i = 0; i < 5; i++) {
        check.record(faceCount: 1, yaw: 10);
      }
      // 30 is only 20 away from the straight photo at 10: not enough yet
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 30), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 36), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: 36), LiveAction.captureTurned);
      // the other side is measured the same way: below 10 - 25 = -15
      expect(check.record(faceCount: 1, yaw: -10), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -16), LiveAction.none);
      expect(check.record(faceCount: 1, yaw: -16), LiveAction.captureOther);
    });

    test('the prompts see the turn from the straight photo', () {
      final check = LiveCheck()..neutralTaken(10);
      expect(check.relative(30), 20);
      expect(LiveCheck().relative(30), 30);
    });

    test('registration takes three photos, a punch two', () {
      expect(FacePurpose.register.poses, 3);
      expect(FacePurpose.punch.poses, 2);
      expect(FacePurpose.authorize.poses, 2);
    });
  });
}
