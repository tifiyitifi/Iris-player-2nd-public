import 'dart:ui';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/hooks/use_gesture.dart';
import 'package:iris/hooks/use_region_gesture.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_player_ui_store.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

/// StoreScope-equivalent that does NOT dispose the global StoreLocator on
/// unmount (mirrors gesture_guide_overlay_test.providerScope).
Widget providerScope(Widget child) {
  return InheritedProvider<StoreLocator>.value(
    value: StoreLocator(),
    startListening: (InheritedContext<StoreLocator?> e, StoreLocator value) {
      final sub = value.changes.listen((_) => e.markNeedsNotifyDependents());
      return sub.cancel;
    },
    lazy: false,
    child: child,
  );
}

const Rect _left = Rect.fromLTWH(0, 0, 0.5, 1);
const Rect _right = Rect.fromLTWH(0.5, 0, 0.5, 1);

Map<GestureIntent, GestureLayout> _layouts() {
  return {
    GestureIntent.tap: const GestureLayout(
      intent: GestureIntent.tap,
      regions: [
        GestureRegion(
          normalizedRect: _left,
          action: GestureAction(type: GestureActionType.toggleControls),
        ),
        GestureRegion(
          normalizedRect: _right,
          action: GestureAction(type: GestureActionType.toggleControls),
        ),
      ],
    ),
    GestureIntent.doubleTap: const GestureLayout(
      intent: GestureIntent.doubleTap,
      regions: [
        GestureRegion(
          normalizedRect: _left,
          action: GestureAction(type: GestureActionType.toggleControls),
          suppressSingleTapAfterDoubleTap: true,
        ),
        GestureRegion(
          normalizedRect: _right,
          action: GestureAction(type: GestureActionType.toggleControls),
        ),
      ],
    ),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  setUpAll(() async {
    await DbModule.init(AppDatabase(NativeDatabase.memory()));
    useAppStore();
    await useAppStore().initialized;
    usePlayerUiStore();
  });

  Gesture? gesture;
  int showCount = 0;

  Future<void> pumpHarness(WidgetTester tester,
      {Map<GestureIntent, GestureLayout> Function()? layouts}) async {
    gesture = null;
    showCount = 0;
    // Pin the panel hidden: `toggleControls` must take the SHOW branch, so a
    // blocked tap is visible as "no increment" instead of a hide.
    usePlayerUiStore().updateIsShowControl(false);
    usePlayerUiStore().updateIsPanelClickArmed(false);
    await tester.pumpWidget(providerScope(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(400, 800)),
        child: Scaffold(
          body: HookBuilder(
            builder: (context) {
              gesture = useRegionGesture(
                layouts: (layouts ?? _layouts)(),
                showControl: () => showCount++,
                hideControl: () {},
                showProgress: () {},
                showSpeedSelector: (_) {},
                showTransientSpeedSelector: (_) {},
                hideSpeedSelector: (_) {},
                updateSelectedSpeed: (_, __) {},
              );
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    )));
    await tester.pump();
  }

  void tapAt(Offset position) {
    final g = gesture!;
    final details =
        TapDownDetails(globalPosition: position, kind: PointerDeviceKind.touch);
    g.onTapDown(details);
    g.onTap();
  }

  void doubleTapAt(Offset position) {
    final g = gesture!;
    final details =
        TapDownDetails(globalPosition: position, kind: PointerDeviceKind.touch);
    g.onTapDown(details);
    g.onDoubleTapDown(details);
    g.onDoubleTap!();
  }

  const Offset leftPoint = Offset(100, 400);
  const Offset rightPoint = Offset(300, 400);

  testWidgets('a single tap inside an armed region does not toggle the panel',
      (tester) async {
    await pumpHarness(tester);

    tapAt(leftPoint);
    expect(showCount, 1, reason: 'a plain tap still toggles before arming');

    doubleTapAt(leftPoint);
    expect(showCount, 2,
        reason: 'the double-tap action itself must keep working');

    tapAt(leftPoint);
    expect(showCount, 2,
        reason: 'the armed region swallows the following single tap');
  });

  testWidgets('a single tap outside the armed region still toggles',
      (tester) async {
    await pumpHarness(tester);

    doubleTapAt(leftPoint);
    expect(showCount, 1);

    tapAt(rightPoint);
    expect(showCount, 2,
        reason: 'only the double-tapped left rect is locked');
  });

  testWidgets('an unchanged rebuild keeps the armed window', (tester) async {
    await pumpHarness(tester);
    doubleTapAt(leftPoint);

    // Same configuration values, new map instance (every parent rebuild).
    await pumpHarness(tester);

    tapAt(leftPoint);
    expect(showCount, 0,
        reason: 'the guard must survive an ordinary rebuild');
  });

  testWidgets('changing the guard configuration drops an armed window',
      (tester) async {
    await pumpHarness(tester);
    doubleTapAt(leftPoint);
    expect(showCount, 1);

    // The user disables the guard (or switches to a profile where it is off).
    await pumpHarness(tester, layouts: () {
      final base = _layouts();
      final original = base[GestureIntent.doubleTap]!;
      return {
        ...base,
        GestureIntent.doubleTap: GestureLayout(
          intent: GestureIntent.doubleTap,
          regions: [
            GestureRegion(
              normalizedRect: original.regions.first.normalizedRect,
              action: original.regions.first.action,
              suppressSingleTapAfterDoubleTap: false,
            ),
            ...original.regions.skip(1),
          ],
        ),
      };
    });

    tapAt(leftPoint);
    expect(showCount, 1,
        reason: 'a disabled guard must not keep swallowing taps armed under '
            'the old configuration');
  });
}
