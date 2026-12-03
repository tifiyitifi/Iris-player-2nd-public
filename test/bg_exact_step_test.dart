import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/engine/background_playback_engine.dart';
import 'package:iris/models/store/app_state.dart' show PlayerBackend;

/// A 副音 engine whose seek never reports back: this is the held-key case,
/// where the engine is still decoding and `position` lags the requested target.
class _LaggingEngine extends BackgroundPlaybackEngine {
  _LaggingEngine()
      : super(backend: PlayerBackend.mediaKit, attachNative: false);

  final List<Duration> seeks = <Duration>[];

  @override
  Future<void> seek(Duration target) async {
    seeks.add(target);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a held exact step accumulates while the position lags', () async {
    final engine = _LaggingEngine();
    addTearDown(engine.dispose);
    engine.position = const Duration(seconds: 10);
    engine.duration = const Duration(minutes: 1);
    final player = engine.asMediaPlayer();

    await player.exactStepRelative(1000);
    await player.exactStepRelative(1000);
    await player.exactStepRelative(1000);

    expect(engine.seeks, const <Duration>[
      Duration(seconds: 11),
      Duration(seconds: 12),
      Duration(seconds: 13),
    ]);
    expect(player.stepIntentTargetMs?.call(), 13000);
  });

  test('a held exact step stops at the seek window, OSD included', () async {
    final engine = _LaggingEngine();
    addTearDown(engine.dispose);
    engine.position = const Duration(seconds: 10);
    engine.duration = const Duration(minutes: 1);
    final player = engine.asMediaPlayer(
      seekFloorMs: 8000,
      seekCeilingMs: 12500,
    );

    await player.exactStepRelative(1000); // 11s
    await player.exactStepRelative(1000); // 12s
    await player.exactStepRelative(1000); // 13s -> window edge 12.5s

    expect(engine.seeks, const <Duration>[
      Duration(seconds: 11),
      Duration(seconds: 12),
      Duration(milliseconds: 12500),
    ]);
    expect(player.stepIntentTargetMs?.call(), 12500,
        reason: 'the OSD target must match the clamped landing');
  });

  test('a new media drops the burst instead of chaining onto it', () async {
    final engine = _LaggingEngine();
    addTearDown(engine.dispose);
    engine.position = const Duration(seconds: 10);
    engine.duration = const Duration(minutes: 1);
    final player = engine.asMediaPlayer();

    await player.exactStepRelative(1000); // 11s
    await engine.stop();
    engine.position = const Duration(seconds: 5);
    engine.duration = const Duration(minutes: 1);
    await player.exactStepRelative(1000); // 6s, not 12s

    expect(engine.seeks.last, const Duration(seconds: 6));
    expect(player.stepIntentTargetMs?.call(), 6000);
  });
}
