import 'package:flutter_test/flutter_test.dart';
import 'package:iris/models/player.dart';
import 'package:iris/utils/seek_tail_guard.dart';

/// Contract of the shared [MediaPlayer.exactStepRelative] capability: real
/// backends supply an accumulating implementation; stub players fall back to
/// one exact absolute seek with the shared tail guard.
MediaPlayer _fakePlayer({
  required Duration position,
  required Duration duration,
  required List<Duration> seeks,
  Future<void> Function(int)? exactImpl,
}) =>
    MediaPlayer(
      isInitializing: false,
      isPlaying: true,
      externalSubtitles: const [],
      position: position,
      duration: duration,
      buffer: Duration.zero,
      width: 0,
      height: 0,
      saveProgress: () async {},
      play: () async {},
      pause: () async {},
      backward: (_) async {},
      forward: (_) async {},
      exactStepRelativeImpl: exactImpl,
      stepBackward: () async {},
      stepForward: () async {},
      seek: (target) async => seeks.add(target),
    );

void main() {
  test('delegates to the backend implementation with the signed delta', () async {
    final deltas = <int>[];
    final seeks = <Duration>[];
    final player = _fakePlayer(
      position: const Duration(seconds: 10),
      duration: const Duration(minutes: 1),
      seeks: seeks,
      exactImpl: (deltaMs) async => deltas.add(deltaMs),
    );

    await player.exactStepRelative(-1000);
    await player.exactStepRelative(5000);

    expect(deltas, <int>[-1000, 5000]);
    expect(seeks, isEmpty, reason: 'the backend owns the seek');
  });

  test('the fallback lands exactly on the requested time', () async {
    final seeks = <Duration>[];
    final player = _fakePlayer(
      position: const Duration(seconds: 10),
      duration: const Duration(minutes: 1),
      seeks: seeks,
    );

    await player.exactStepRelative(1000);
    await player.exactStepRelative(-2000);

    // The stub's `position` is a fixed snapshot, so each call re-anchors there
    // (a real backend accumulates onto the pending landing instead).
    expect(seeks, <Duration>[
      const Duration(seconds: 11),
      const Duration(seconds: 8),
    ]);
  });

  test('the fallback keeps the shared tail guard and drops unknown durations',
      () async {
    final seeks = <Duration>[];
    final tail = _fakePlayer(
      position: Duration(milliseconds: 60000 - kSeekTailGuardMs + 1),
      duration: const Duration(minutes: 1),
      seeks: seeks,
    );

    await tail.exactStepRelative(1000);
    expect(seeks, <Duration>[
      Duration(milliseconds: 60000 - kSeekTailGuardMs),
    ]);

    final unknown = _fakePlayer(
      position: const Duration(seconds: 5),
      duration: Duration.zero,
      seeks: seeks,
    );
    await unknown.exactStepRelative(1000);
    expect(seeks, hasLength(1));
  });
}
