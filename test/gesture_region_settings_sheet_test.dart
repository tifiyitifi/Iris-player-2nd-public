import 'package:flutter/cupertino.dart'
    show CupertinoTimerPicker, CupertinoTimerPickerMode;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_region_editor/gesture_region_settings_sheet.dart';

Widget _host({required GestureRegion current}) {
  const allowed = [
    GestureActionType.none,
    GestureActionType.playPause,
    GestureActionType.seekForward,
    GestureActionType.seekBackward,
    GestureActionType.openTagPlaySheet,
  ];

  return MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => showGestureRegionSettingsSheet(
              context,
              intent: GestureIntent.doubleTap,
              allowedActions: allowed,
              current: current,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

GestureRegion _current({bool guard = false, int seconds = kDefaultTapGuardSeconds}) {
  return GestureRegion(
    normalizedRect: const Rect.fromLTWH(0, 0, 0.5, 1),
    action: const GestureAction(type: GestureActionType.seekForward),
    suppressSingleTapAfterDoubleTap: guard,
    suppressSingleTapSeconds: seconds,
  );
}

Future<void> _openSheet(WidgetTester tester, GestureRegion current) async {
  await tester.pumpWidget(_host(current: current));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the double-tap region sheet shows the tap guard and its wheels',
      (tester) async {
    await _openSheet(tester, _current());

    expect(find.text('区域设置'), findsOneWidget);
    expect(find.text('功能'), findsOneWidget);
    expect(find.text('双击后忽略单击'), findsOneWidget);
    expect(find.text('快进'), findsOneWidget);
    expect(find.byType(CupertinoTimerPicker), findsNothing,
        reason: 'the wheels stay hidden until the guard is enabled');
  });

  testWidgets('the guard defaults to ten seconds when enabled', (tester) async {
    await _openSheet(tester, _current());

    await tester.tap(find.text('双击后忽略单击'));
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoTimerPicker), findsOneWidget);
    expect(find.textContaining('10 秒'), findsOneWidget);
    expect(
      tester
          .widget<CupertinoTimerPicker>(find.byType(CupertinoTimerPicker))
          .mode,
      CupertinoTimerPickerMode.hms,
    );
  });

  testWidgets('the guard hint writes the window with units, not a clock',
      (tester) async {
    await _openSheet(tester, _current(guard: true));
    await tester.pumpAndSettle();

    expect(find.textContaining('10 秒内'), findsOneWidget);
    expect(find.textContaining('10:00'), findsNothing);
  });

  test('zero duration is not confirmable', () {
    expect(
      tapGuardCanConfirm(enabled: true, duration: Duration.zero),
      isFalse,
    );
    expect(
      tapGuardCanConfirm(enabled: true, duration: const Duration(seconds: 1)),
      isTrue,
    );
    expect(
      tapGuardCanConfirm(enabled: false, duration: Duration.zero),
      isTrue,
      reason: 'a disabled guard may keep a zero draft; nothing is armed',
    );
  });
}
