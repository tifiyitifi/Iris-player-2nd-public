import 'package:flutter_test/flutter_test.dart';
import 'package:iris/models/store/gesture/gesture_region_layout.dart';
import 'package:iris/models/store/gesture_region.dart';

/// The shipped default double-tap layouts carry the single-tap guard on every
/// seek cell: a late second tap during rapid stepping must not flash the panel.
void main() {
  group('default double-tap layouts', () {
    test('seek regions ship with the single-tap guard on', () {
      for (final entry in defaultGestureLayoutProfiles.entries) {
        final layout = entry.value[GestureIntent.doubleTap];
        expect(layout, isNotNull, reason: entry.key);
        for (final region in layout!.regions) {
          final bool isSeek =
              region.action.type == GestureActionType.seekForward ||
                  region.action.type == GestureActionType.seekBackward;
          expect(
            region.suppressSingleTapAfterDoubleTap,
            isSeek,
            reason: '${entry.key} / ${region.action.type.name}',
          );
          if (isSeek) {
            expect(
              region.suppressSingleTapSeconds,
              kDefaultTapGuardSeconds,
              reason: '${entry.key} / ${region.action.type.name}',
            );
            expect(hasActiveTapGuard(region), isTrue);
          }
        }
      }
    });

    test('non-double-tap intents stay unarmed', () {
      for (final entry in defaultGestureLayoutProfiles.entries) {
        entry.value.forEach((intent, layout) {
          if (intent == GestureIntent.doubleTap) return;
          for (final region in layout.regions) {
            expect(
              region.suppressSingleTapAfterDoubleTap,
              isFalse,
              reason: '${entry.key} / ${intent.name}',
            );
          }
        });
      }
    });
  });
}
