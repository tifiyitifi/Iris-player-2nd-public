import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_region_editor/gesture_settings_entry.dart';
import 'package:iris/store/use_app_store.dart';

/// The gesture-region editor forces landscape and then restores the user's
/// setting. Both writes must go through `AppOrientationApplier`, otherwise the
/// editor downgrades the gravity sensor mode (and the portrait/landscape lock)
/// to `USER_*`/`FULL_USER` until the next setting change.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel sensorChannel = MethodChannel('iris/orientation');
  final List<MethodCall> sensorCalls = <MethodCall>[];
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    sensorCalls.clear();
    messenger.setMockMethodCallHandler(sensorChannel, (call) async {
      sensorCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(sensorChannel, null);
  });

  testWidgets('forces landscape and restores through the single writer',
      (tester) async {
    await useAppStore()
        .updateRuntimeOrientation(ScreenOrientation.portrait);
    await useAppStore().updateFollowGravityOrientation(true);

    late BuildContext context;
    await tester.pumpWidget(
      StoreScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (BuildContext ctx) {
              context = ctx;
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final NavigatorState navigator = Navigator.of(context);
    final Future<void> editor = pushGestureRegionEditor(
      context: context,
      navigator: navigator,
      profileKey: kLayoutRegionRightSide,
      intent: GestureIntent.tap,
      appStore: useAppStore(),
      shouldForceLandscape: true,
      // The test host is desktop; force the Android channel path on.
      sensorAvailableOverride: true,
    );
    await tester.pumpAndSettle();

    expect(
      sensorCalls.map((MethodCall call) => call.arguments),
      contains('sensorLandscape'),
      reason: 'forcing landscape keeps the gravity sensor source',
    );

    navigator.pop();
    await tester.pumpAndSettle();
    await editor;

    expect(
      sensorCalls.last.arguments,
      'sensorPortrait',
      reason: 'closing restores the resolved runtime/gravity request',
    );
  });
}
