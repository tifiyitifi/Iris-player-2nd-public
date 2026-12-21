import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/models/store/gesture/tap_suppression_window.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_region_editor/gesture_editor_models.dart';

GestureRegion _region({
  required Rect rect,
  required GestureActionType action,
  bool guard = false,
  int seconds = kDefaultTapGuardSeconds,
}) {
  return GestureRegion(
    normalizedRect: rect,
    action: GestureAction(type: action),
    suppressSingleTapAfterDoubleTap: guard,
    suppressSingleTapSeconds: seconds,
  );
}

Map<GestureIntent, GestureLayout> _layouts(List<GestureRegion> regions) {
  return {
    GestureIntent.tap: GestureLayout(
      intent: GestureIntent.tap,
      regions: const [
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0, 0, 1, 1),
          action: GestureAction(type: GestureActionType.toggleControls),
        ),
      ],
    ),
    GestureIntent.doubleTap: GestureLayout(
      intent: GestureIntent.doubleTap,
      regions: regions,
    ),
  };
}

void main() {
  final left = Rect.fromLTWH(0, 0, 0.5, 1);
  final right = Rect.fromLTWH(0.5, 0, 0.5, 1);
  final t0 = DateTime(2026, 1, 1, 12);

  group('GestureRegion JSON compatibility', () {
    test('old region JSON loads with the guard disabled', () {
      final region = GestureRegion.fromJson({
        'normalizedRect': {
          'left': 0.0,
          'top': 0.0,
          'width': 0.5,
          'height': 1.0,
        },
        'action': {'type': 'seekForward'},
      });

      expect(region.suppressSingleTapAfterDoubleTap, isFalse);
      expect(region.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
      expect(hasActiveTapGuard(region), isFalse);
    });

    test('the guard fields survive a JSON round trip', () {
      final source = _region(
        rect: left,
        action: GestureActionType.seekForward,
        guard: true,
        seconds: 125,
      );
      final restored = GestureRegion.fromJson(
        jsonDecode(jsonEncode(source)) as Map<String, dynamic>,
      );

      expect(restored.suppressSingleTapAfterDoubleTap, isTrue);
      expect(restored.suppressSingleTapSeconds, 125);
      expect(hasActiveTapGuard(restored), isTrue);
    });
  });

  group('guard configuration', () {
    test('the guard requires a real action and a positive window', () {
      expect(
        hasActiveTapGuard(_region(
          rect: left,
          action: GestureActionType.seekForward,
          guard: true,
          seconds: 10,
        )),
        isTrue,
      );
      expect(
        hasActiveTapGuard(_region(
          rect: left,
          action: GestureActionType.none,
          guard: true,
          seconds: 10,
        )),
        isFalse,
      );
      expect(
        hasActiveTapGuard(_region(
          rect: left,
          action: GestureActionType.seekForward,
          guard: false,
          seconds: 10,
        )),
        isFalse,
      );
      expect(
        hasActiveTapGuard(_region(
          rect: left,
          action: GestureActionType.seekForward,
          guard: true,
          seconds: 0,
        )),
        isFalse,
      );
    });

    test('a confirmed double tap arms only its own region', () {
      final layouts = _layouts([
        _region(
          rect: left,
          action: GestureActionType.seekForward,
          guard: true,
        ),
        _region(
          rect: right,
          action: GestureActionType.seekBackward,
          guard: true,
        ),
      ]);
      final hit = resolveRegion(
        intent: GestureIntent.doubleTap,
        normalizedPos: const Offset(0.25, 0.5),
        layouts: layouts,
      );
      expect(hit, isNotNull);
      expect(hit!.normalizedRect, left);

      final window = TapSuppressionWindow();
      window.arm(normalizedRect: hit.normalizedRect, now: t0, window: const Duration(minutes: 10));

      expect(
        window.blocks(normalizedPos: const Offset(0.25, 0.5), now: t0),
        isTrue,
        reason: 'the double-tapped (left) region is locked',
      );
      expect(
        window.blocks(normalizedPos: const Offset(0.75, 0.5), now: t0),
        isFalse,
        reason: 'the untouched (right) region stays free',
      );
    });
  });

  group('TapSuppressionWindow', () {
    test('a tap inside an armed region is blocked until the window ends', () {
      final window = TapSuppressionWindow();
      window.arm(
        normalizedRect: left,
        now: t0,
        window: const Duration(minutes: 10),
      );

      expect(
        window.blocks(
          normalizedPos: const Offset(0.2, 0.4),
          now: t0.add(const Duration(minutes: 9, seconds: 59)),
        ),
        isTrue,
      );
      expect(
        window.blocks(
          normalizedPos: const Offset(0.2, 0.4),
          now: t0.add(const Duration(minutes: 10)),
        ),
        isFalse,
        reason: 'the window is half-open: expiry allows the tap again',
      );
    });

    test('a tap outside the armed region stays free', () {
      final window = TapSuppressionWindow();
      window.arm(
        normalizedRect: left,
        now: t0,
        window: const Duration(minutes: 10),
      );

      expect(
        window.blocks(
          normalizedPos: const Offset(0.9, 0.5),
          now: t0.add(const Duration(seconds: 1)),
        ),
        isFalse,
      );
    });

    test('re-arming restarts the window', () {
      final window = TapSuppressionWindow();
      window.arm(
        normalizedRect: left,
        now: t0,
        window: const Duration(minutes: 10),
      );
      final rearm = t0.add(const Duration(minutes: 9));
      window.arm(
        normalizedRect: left,
        now: rearm,
        window: const Duration(minutes: 10),
      );

      expect(
        window.blocks(
          normalizedPos: const Offset(0.2, 0.4),
          now: t0.add(const Duration(minutes: 15)),
        ),
        isTrue,
        reason: 'the second double tap moved the end by another ten minutes',
      );
      expect(
        window.blocks(
          normalizedPos: const Offset(0.2, 0.4),
          now: t0.add(const Duration(minutes: 19, seconds: 1)),
        ),
        isFalse,
      );
    });

    test('a zero window never arms', () {
      final window = TapSuppressionWindow();
      window.arm(
        normalizedRect: left,
        now: t0,
        window: Duration.zero,
      );

      expect(
        window.blocks(normalizedPos: const Offset(0.2, 0.4), now: t0),
        isFalse,
      );
    });
  });

  group('editor topology', () {
    test('moving a split line keeps the guard on the inherited cell', () {
      final oldLayout = GestureLayout(
        intent: GestureIntent.doubleTap,
        regions: [
          _region(
            rect: left,
            action: GestureActionType.seekBackward,
            guard: true,
            seconds: 900,
          ),
          _region(
            rect: right,
            action: GestureActionType.seekForward,
          ),
        ],
      );
      final movedLine = EditableLine(axis: LineAxis.vertical, value: 0.6);
      final rebuilt = LayoutTopology(lines: [movedLine])
          .rebuildLayoutFrom(oldLayout, GestureIntent.doubleTap);

      final inherited = rebuilt.regions.firstWhere(
        (r) => r.normalizedRect.left < 0.01,
      );
      expect(inherited.suppressSingleTapAfterDoubleTap, isTrue);
      expect(inherited.suppressSingleTapSeconds, 900);
      expect(inherited.action.type, GestureActionType.seekBackward);

      final other = rebuilt.regions.firstWhere(
        (r) => r.normalizedRect.left > 0.5,
      );
      expect(other.suppressSingleTapAfterDoubleTap, isFalse);
    });
  });
}
