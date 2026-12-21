import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/engine/bg_engine_residency.dart';
import 'package:iris/features/background_playback/model/background_playback_state.dart';
import 'package:iris/features/background_playback/services/bg_resource_defaults.dart';

/// E: 副音 builds no resource at launch, loads on demand, and keeps the engine
/// for the session - only an explicit release drops it. Old persisted opt-ins
/// are reset once.
void main() {
  test('a fresh install builds no 副音 engine at launch', () {
    const state = BackgroundPlaybackState();
    expect(state.keepWarmPlayer, isFalse);
    expect(state.startArmed, isFalse);

    final residency = BgEngineResidency();
    expect(
      residency.want(enabled: false, keepWarm: state.keepWarmPlayer),
      isFalse,
    );
  });

  test('an old startArmed row is reset once', () {
    final first = bgResourceFlagsAfterReset(
      markerPresent: false,
      keepWarm: true,
      startArmed: true,
    );
    expect(first.keepWarm, isFalse);
    expect(first.startArmed, isFalse,
        reason: 'without the marker the stored rows are ignored');

    // A later deliberate opt-in writes the marker, and survives.
    final second = bgResourceFlagsAfterReset(
      markerPresent: true,
      keepWarm: true,
      startArmed: true,
    );
    expect(second.keepWarm, isTrue);
    expect(second.startArmed, isTrue);
  });

  test('the engine stays resident after the first load', () {
    final residency = BgEngineResidency();
    expect(residency.want(enabled: false, keepWarm: false), isFalse);

    residency.markBuilt();

    expect(residency.want(enabled: false, keepWarm: false), isTrue,
        reason: 'releasing and rebuilding the native player is the black '
            'flash; residency is for the whole session');
  });

  test('an explicit release starts a fresh latch', () {
    final residency = BgEngineResidency()..markBuilt();
    expect(residency.want(enabled: false, keepWarm: false), isTrue);

    // released: the runtime keys its latch on the release sequence and
    // memoizes a NEW instance, so the old residency is simply dropped.
    final released = BgEngineResidency();
    expect(released.want(enabled: false, keepWarm: false), isFalse,
        reason: 'nothing is wanted once the explicit release retires the latch');
    expect(released.want(enabled: true, keepWarm: false), isTrue);
  });

  test('the release signal is session-only', () {
    final json = const BackgroundPlaybackState()
        .copyWith(engineReleaseSeq: 7)
        .toJson();
    expect(json.containsKey('engineReleaseSeq'), isFalse);
    expect(BackgroundPlaybackState.fromJson(json).engineReleaseSeq, 0);
  });
}
