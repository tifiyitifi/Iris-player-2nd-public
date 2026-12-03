import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/gravity_orientation/domain/app_orientation_request.dart';
import 'package:iris/models/store/app_state.dart';

/// The pure mapping behind the gravity switch: same axis, different source
/// (system lock vs sensor).
void main() {
  group('resolveAppOrientation', () {
    test('the switch off keeps the legacy orientation requests', () {
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.device,
          followGravity: false,
        ),
        AppOrientationRequest.device,
      );
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.landscape,
          followGravity: false,
        ),
        AppOrientationRequest.landscape,
      );
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.portrait,
          followGravity: false,
        ),
        AppOrientationRequest.portrait,
      );
    });

    test('the switch on upgrades every mode to its sensor variant', () {
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.device,
          followGravity: true,
        ),
        AppOrientationRequest.sensorFull,
      );
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.landscape,
          followGravity: true,
        ),
        AppOrientationRequest.sensorLandscape,
      );
      expect(
        resolveAppOrientation(
          runtime: ScreenOrientation.portrait,
          followGravity: true,
        ),
        AppOrientationRequest.sensorPortrait,
      );
    });

    test('only the gravity requests carry a sensor wire name', () {
      expect(AppOrientationRequest.sensorFull.sensorWireName, 'fullSensor');
      expect(AppOrientationRequest.sensorLandscape.sensorWireName,
          'sensorLandscape');
      expect(AppOrientationRequest.sensorPortrait.sensorWireName,
          'sensorPortrait');
      for (final AppOrientationRequest request in <AppOrientationRequest>[
        AppOrientationRequest.device,
        AppOrientationRequest.landscape,
        AppOrientationRequest.portrait,
      ]) {
        expect(request.isSensor, isFalse);
        expect(request.sensorWireName, isNull);
      }
    });
  });

  group('gestureEditorOrientationRequest', () {
    test('forcing landscape keeps the gravity source', () {
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: true,
          runtime: ScreenOrientation.portrait,
          followGravity: true,
          sensorAvailable: true,
        ),
        AppOrientationRequest.sensorLandscape,
      );
    });

    test('restoring re-resolves the runtime axis and gravity switch', () {
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: false,
          runtime: ScreenOrientation.portrait,
          followGravity: true,
          sensorAvailable: true,
        ),
        AppOrientationRequest.sensorPortrait,
      );
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: false,
          runtime: ScreenOrientation.device,
          followGravity: true,
          sensorAvailable: true,
        ),
        AppOrientationRequest.sensorFull,
      );
    });

    test('the switch off stays on the legacy requests', () {
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: true,
          runtime: ScreenOrientation.portrait,
          followGravity: false,
          sensorAvailable: true,
        ),
        AppOrientationRequest.landscape,
      );
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: false,
          runtime: ScreenOrientation.portrait,
          followGravity: false,
          sensorAvailable: true,
        ),
        AppOrientationRequest.portrait,
      );
    });

    test('a platform without the channel never asks for a sensor mode', () {
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: true,
          runtime: ScreenOrientation.portrait,
          followGravity: true,
          sensorAvailable: false,
        ),
        AppOrientationRequest.landscape,
      );
      expect(
        gestureEditorOrientationRequest(
          forceLandscape: false,
          runtime: ScreenOrientation.device,
          followGravity: true,
          sensorAvailable: false,
        ),
        AppOrientationRequest.device,
      );
    });
  });
}
