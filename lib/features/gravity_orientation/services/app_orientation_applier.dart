import 'package:flutter/services.dart';
import 'package:iris/features/gravity_orientation/domain/app_orientation_request.dart';

/// The ONE writer of the preferred orientation.
///
/// `Activity.requestedOrientation` is last-one-wins, so mixing this channel with
/// direct `SystemChrome` calls elsewhere would make the gravity switch appear
/// to work only intermittently. Keep every request on this funnel.
abstract final class AppOrientationApplier {
  /// Backed by `MainActivity`: Flutter has no `SENSOR_*` API.
  static const MethodChannel channel = MethodChannel('iris/orientation');

  static Future<void> apply(AppOrientationRequest request) async {
    // Best effort (ADR/design): a platform without the channel or a rejected
    // assignment must keep the current orientation, never surface an async
    // error to the app.
    try {
      final String? sensorMode = request.sensorWireName;
      if (sensorMode != null) {
        await channel.invokeMethod<void>('setSensorMode', sensorMode);
        return;
      }
      await SystemChrome.setPreferredOrientations(switch (request) {
        AppOrientationRequest.device => const <DeviceOrientation>[],
        AppOrientationRequest.landscape => const <DeviceOrientation>[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
        AppOrientationRequest.portrait => const <DeviceOrientation>[
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
          ],
        _ => const <DeviceOrientation>[],
      });
    } on PlatformException {
      // Keep the current orientation.
    } on MissingPluginException {
      // Desktop/iOS: no orientation channel, nothing to apply.
    }
  }
}
