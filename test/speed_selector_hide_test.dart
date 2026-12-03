import 'package:flutter_test/flutter_test.dart';
import 'package:iris/globals.dart' show speedSelectorItemWidth;
import 'package:iris/pages/player/overlays/gesture_overlay.dart';

/// The speed selector's hide animation must never gate the hide itself: an
/// off-grid rate (a preset chip) has no `speedStops` index, and the old early
/// return left the overlay on screen forever.
void main() {
  test('an on-grid rate slides by the stop distance', () {
    expect(
      speedSelectorHideOffset(1.0, 1.5),
      closeTo(5 * speedSelectorItemWidth, 1e-9),
    );
  });

  test('an off-grid preset rate skips the slide but still hides', () {
    expect(speedSelectorHideOffset(0.25, 1.0), isNull);
    expect(speedSelectorHideOffset(1.0, 0.75), isNull);
  });
}
