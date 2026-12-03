import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/gravity_orientation/domain/app_orientation_request.dart';
import 'package:iris/features/gravity_orientation/services/app_orientation_applier.dart';

/// One writer: sensor requests go to the Android channel, legacy requests stay
/// on Flutter's SystemChrome path and never touch the channel.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel sensorChannel = MethodChannel('iris/orientation');
  final List<MethodCall> sensorCalls = <MethodCall>[];
  final List<MethodCall> platformCalls = <MethodCall>[];
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    sensorCalls.clear();
    platformCalls.clear();
    messenger.setMockMethodCallHandler(sensorChannel, (call) async {
      sensorCalls.add(call);
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(sensorChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('a sensor request sends the Android sensor mode', () async {
    await AppOrientationApplier.apply(AppOrientationRequest.sensorLandscape);

    expect(sensorCalls, hasLength(1));
    expect(sensorCalls.single.method, 'setSensorMode');
    expect(sensorCalls.single.arguments, 'sensorLandscape');
    expect(
      platformCalls.where((c) => c.method == 'SystemChrome.setPreferredOrientations'),
      isEmpty,
    );
  });

  test('a legacy request uses SystemChrome and never the channel', () async {
    await AppOrientationApplier.apply(AppOrientationRequest.landscape);

    expect(sensorCalls, isEmpty);

    final MethodCall call = platformCalls.lastWhere(
      (c) => c.method == 'SystemChrome.setPreferredOrientations',
    );
    expect(call.arguments, <String>[
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
  });

  test('a rejected assignment is swallowed as best effort', () async {
    messenger.setMockMethodCallHandler(sensorChannel, (call) async {
      throw PlatformException(code: 'orientation_failed');
    });

    await expectLater(
      AppOrientationApplier.apply(AppOrientationRequest.sensorLandscape),
      completes,
    );
  });

  test('a platform without the orientation channel is swallowed', () async {
    messenger.setMockMethodCallHandler(sensorChannel, (call) async {
      throw MissingPluginException('no orientation handler');
    });

    await expectLater(
      AppOrientationApplier.apply(AppOrientationRequest.sensorLandscape),
      completes,
    );
  });
}
