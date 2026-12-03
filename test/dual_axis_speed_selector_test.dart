import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/speed/model/speed_gesture_math.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/pages/player/overlays/dual_axis_speed_selector.dart';

Future<void> _pump(WidgetTester tester, SpeedGestureRow row) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: DualAxisSpeedSelector(
        selectedSpeed: 1.5,
        initialSpeed: 1.0,
        row: row,
        rowOffset: 0,
      ),
    ),
  ));
  // Deferred l10n delegates load async.
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('two horizontal bars render with the whole bar active',
      (tester) async {
    await _pump(tester, SpeedGestureRow.whole);
    expect(find.byKey(const ValueKey('dual-speed-row-whole')), findsOneWidget);
    expect(find.byKey(const ValueKey('dual-speed-row-tenths')), findsOneWidget);
    expect(find.byKey(const ValueKey('dual-speed-active-whole')), findsOneWidget);
    expect(find.byKey(const ValueKey('dual-speed-active-tenths')), findsNothing);
  });

  testWidgets('the tenths bar is active by default', (tester) async {
    await _pump(tester, SpeedGestureRow.tenths);
    expect(find.byKey(const ValueKey('dual-speed-active-whole')), findsNothing);
    expect(find.byKey(const ValueKey('dual-speed-active-tenths')), findsOneWidget);
  });
}
