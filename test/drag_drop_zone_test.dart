import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/actions/drag_drop_play_handler.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';

void main() {
  group('clampDropAppendPercent', () {
    test('missing value degrades to the 35% default', () {
      expect(clampDropAppendPercent(null), 35);
    });

    test('hard-clamps to 10–90 regardless of the configured value', () {
      expect(clampDropAppendPercent(5), 10);
      expect(clampDropAppendPercent(95), 90);
      expect(clampDropAppendPercent(45), 45);
    });
  });

  group('resolveDropZone', () {
    const width = 100.0;
    const height = 100.0;
    const percent = 30.0;

    DragDropZone at(double x, double y, {double appendPercent = percent}) =>
        resolveDropZone(
          localX: x,
          localY: y,
          boxWidth: width,
          boxHeight: height,
          appendPercent: appendPercent,
        );

    test('the top strip splits horizontally 35 / 30 / 35', () {
      expect(at(0, 0), DragDropZone.appendHead);
      expect(at(34.9, 0), DragDropZone.appendHead);
      expect(at(35, 0), DragDropZone.appendMiddle);
      expect(at(64.9, 0), DragDropZone.appendMiddle);
      expect(at(65, 0), DragDropZone.appendTail);
      expect(at(100, 0), DragDropZone.appendTail);
    });

    test('on/after the split line overrides and plays, whatever x is', () {
      for (final x in [0.0, 35.0, 65.0, 100.0]) {
        expect(at(x, 30), DragDropZone.override);
        expect(at(x, 90), DragDropZone.override);
      }
    });

    test('the configured split is clamped before comparing', () {
      // 5 -> clamped to 10, so 9 still appends while 10 overrides.
      expect(at(50, 9, appendPercent: 5), DragDropZone.appendMiddle);
      expect(at(50, 10, appendPercent: 5), DragDropZone.override);
      // 95 -> clamped to 90.
      expect(at(50, 89, appendPercent: 95), DragDropZone.appendMiddle);
      expect(at(50, 90, appendPercent: 95), DragDropZone.override);
    });

    test('unknown height or width degrades to override (play)', () {
      expect(
        resolveDropZone(
          localX: 0,
          localY: 0,
          boxWidth: width,
          boxHeight: 0,
          appendPercent: percent,
        ),
        DragDropZone.override,
      );
      expect(
        resolveDropZone(
          localX: 0,
          localY: 0,
          boxWidth: 0,
          boxHeight: height,
          appendPercent: percent,
        ),
        DragDropZone.override,
      );
    });

    test('the zone carries its head/tail placement', () {
      expect(DragDropZone.appendHead.placement,
          ScenarioPlacement.head);
      expect(DragDropZone.appendTail.placement,
          ScenarioPlacement.tail);
      expect(DragDropZone.appendMiddle.placement, isNull);
      expect(DragDropZone.override.placement, isNull);
      expect(DragDropZone.override.isAppend, isFalse);
      expect(DragDropZone.appendMiddle.isAppend, isTrue);
    });
  });
}
