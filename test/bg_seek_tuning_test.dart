import 'package:flutter_test/flutter_test.dart';
import 'package:iris/hooks/player/seek_tuning.dart';

/// The foreground hook and the 副音 engine must pin the SAME mpv seek/cache
/// properties. The secondary runtime used to keep media_kit's defaults
/// (`hr-seek-framedrop=no`, 32MiB demuxer cache), which is exactly why seeking
/// it felt laggy while the video was smooth.
void main() {
  group('mpvSeekTuningProperties', () {
    test('pins frame dropping and both demuxer caches', () {
      final p = mpvSeekTuningProperties(
        cacheMaxBytes: 150 * 1024 * 1024,
        cacheBackBytes: 64 * 1024 * 1024,
      );
      expect(p['hr-seek'], 'yes');
      expect(p['hr-seek-framedrop'], 'yes',
          reason: 'without it every precise seek decodes every frame');
      expect(p['demuxer-max-bytes'], '${150 * 1024 * 1024}');
      expect(p['demuxer-max-back-bytes'], '${64 * 1024 * 1024}');
    });

    test('the backward cache never exceeds the forward one', () {
      final p = mpvSeekTuningProperties(
        cacheMaxBytes: 64 * 1024 * 1024,
        cacheBackBytes: 300 * 1024 * 1024,
      );
      expect(p['demuxer-max-back-bytes'], '${64 * 1024 * 1024}',
          reason: 'mpv rejects a backward cache larger than the forward one');
    });
  });

  group('step window', () {
    test('an unwindowed step keeps its delta', () {
      expect(
        stepDeltaWithinWindow(baseMs: 5000, deltaMs: 1000),
        1000,
      );
      expect(
        clampStepTargetWithinWindow(targetMs: 6000),
        6000,
      );
    });

    test('a forward step stops at the ceiling', () {
      // 仅当前 + 高同步: the sub-audio file may only cover the video's span.
      expect(
        clampStepTargetWithinWindow(
          targetMs: 6000,
          floorMs: 3000,
          ceilingMs: 5500,
        ),
        5500,
      );
      expect(
        stepDeltaWithinWindow(
          baseMs: 5000,
          deltaMs: 1000,
          floorMs: 3000,
          ceilingMs: 5500,
        ),
        500,
        reason: 'media_kit receives a delta, so the clamp is expressed as one',
      );
    });

    test('a backward step stops at the floor', () {
      expect(
        stepDeltaWithinWindow(
          baseMs: 4000,
          deltaMs: -1000,
          floorMs: 3500,
          ceilingMs: 9000,
        ),
        -500,
      );
    });

    test('a step already outside the window lands on the nearest edge', () {
      // The picture ran past the ceiling (a window that just shrank): a
      // forward press must not move further, and a backward one must not
      // jump past the floor.
      expect(
        clampStepTargetWithinWindow(
          targetMs: 9000,
          floorMs: 3000,
          ceilingMs: 8000,
        ),
        8000,
      );
      expect(
        stepDeltaWithinWindow(
          baseMs: 9000,
          deltaMs: -1000,
          floorMs: 3000,
          ceilingMs: 8000,
        ),
        -1000,
        reason: '9000 - 1000 is still inside the window',
      );
    });
  });
}
