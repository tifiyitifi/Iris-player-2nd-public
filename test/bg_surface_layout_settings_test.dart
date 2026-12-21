import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/contributions/background_playback_settings_contribution.dart';
import 'package:iris/features/background_playback/model/background_playback_state.dart';
import 'package:iris/features/background_playback/model/enum/bg_pip_anchor.dart';
import 'package:iris/features/background_playback/model/enum/bg_split_axis.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/services/bg_surface_layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  test('the surface layout defaults', () {
    const s = BackgroundPlaybackState();
    expect(s.bgVideoLayout, BgVideoLayout.fullscreen);
    expect(s.bgPipAnchor, BgPipAnchor.bottomRight);
    expect(s.bgPipSizePercent, 30);
    expect(s.bgSplitAxis, BgSplitAxis.horizontal);
    expect(s.bgSplitPrimaryPercent, 70);
  });

  test('normalizeLoaded clamps the persisted percents', () {
    final s = BackgroundPlaybackStore.normalizeLoaded(
      const BackgroundPlaybackState()
          .copyWith(bgPipSizePercent: 99, bgSplitPrimaryPercent: 1),
    );
    expect(s.bgPipSizePercent, kMaxBgPipSizePercent);
    expect(s.bgSplitPrimaryPercent, kMinBgSplitPrimaryPercent);
  });

  test('the setters clamp and persist', () async {
    final store = useBackgroundPlaybackStore();
    await store.initialized;

    await store.setBgPipSizePercent(5);
    expect(store.state.bgPipSizePercent, kMinBgPipSizePercent);
    await store.setBgPipSizePercent(99);
    expect(store.state.bgPipSizePercent, kMaxBgPipSizePercent);
    await store.setBgSplitPrimaryPercent(10);
    expect(store.state.bgSplitPrimaryPercent, kMinBgSplitPrimaryPercent);
    await store.setBgSplitPrimaryPercent(90);
    expect(store.state.bgSplitPrimaryPercent, kMaxBgSplitPrimaryPercent);
    await store.setBgPipAnchor(BgPipAnchor.center);
    expect(store.state.bgPipAnchor, BgPipAnchor.center);
    await store.setBgSplitAxis(BgSplitAxis.vertical);
    expect(store.state.bgSplitAxis, BgSplitAxis.vertical);

    // Restore the defaults so the shared store does not leak into later files.
    await store.setBgPipAnchor(BgPipAnchor.bottomRight);
    await store.setBgSplitAxis(BgSplitAxis.horizontal);
    await store.setBgPipSizePercent(30);
    await store.setBgSplitPrimaryPercent(70);
  });

  test('each sub-option row is owned by exactly one layout', () {
    BgVideoLayout? owner(String key) =>
        BackgroundPlaybackSettingsContribution.layoutOwnerOf(key);
    expect(owner('background_playback.pipAnchor'), BgVideoLayout.pip);
    expect(owner('background_playback.pipSizePercent'), BgVideoLayout.pip);
    expect(owner('background_playback.splitAxis'), BgVideoLayout.split);
    expect(
        owner('background_playback.splitPrimaryPercent'), BgVideoLayout.split);
    expect(owner('background_playback.videoLayout'), isNull);
    expect(owner('background_playback.rateLock'), isNull);
  });
}
