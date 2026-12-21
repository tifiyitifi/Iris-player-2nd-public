import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/models/file.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/utils/app_instance.dart';

FileItem _f(String n) => FileItem(name: n, uri: 'file:///$n', path: [n]);

/// The picture action has ONE owner: fullscreen flips the shown picture,
/// pip/split toggle the floating 副音 pane.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  setUp(() {
    setKvStoreForTest(MemoryKvStore());
    AppInstance.debugReset();
  });

  tearDown(() {
    resetKvStoreForTest();
    AppInstance.debugReset();
  });

  Future<BackgroundPlaybackStore> liveStore() async {
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      queue: [_f('a')],
      currentIndex: 0,
      displayTarget: ControlTarget.foreground,
      showBgVideo: false,
      bgVideoLayout: BgVideoLayout.fullscreen,
    ));
    return bg;
  }

  test('fullscreen arms the picture and flips the display target', () async {
    final bg = await liveStore();
    await bg.toggleBgPicture();
    expect(bg.state.showBgVideo, isTrue);
    expect(bg.state.displayTarget, ControlTarget.background);
    await bg.toggleBgPicture();
    expect(bg.state.displayTarget, ControlTarget.foreground);
  });

  test('pip toggles the floating pane without touching the display target',
      () async {
    final bg = await liveStore();
    await bg.setBgVideoLayout(BgVideoLayout.pip);
    bg.set(bg.state.copyWith(displayTarget: ControlTarget.background));

    await bg.toggleBgPicture();
    expect(bg.state.showBgVideo, isTrue);
    expect(bg.state.displayTarget, ControlTarget.background,
        reason: 'the display target is irrelevant for pip');

    await bg.toggleBgPicture();
    expect(bg.state.showBgVideo, isFalse);
    expect(bg.state.displayTarget, ControlTarget.background);
  });

  test('split toggles the floating pane the same way', () async {
    final bg = await liveStore();
    await bg.setBgVideoLayout(BgVideoLayout.split);
    await bg.toggleBgPicture();
    expect(bg.state.showBgVideo, isTrue);
    await bg.toggleBgPicture();
    expect(bg.state.showBgVideo, isFalse);
    expect(bg.state.displayTarget, ControlTarget.foreground);
  });

  test('bgPictureShown follows the layout', () async {
    final bg = await liveStore();
    expect(bg.state.bgPictureShown, isFalse);
    bg.set(bg.state.copyWith(displayTarget: ControlTarget.background));
    expect(bg.state.bgPictureShown, isTrue);
    await bg.setBgVideoLayout(BgVideoLayout.pip);
    expect(bg.state.bgPictureShown, isFalse,
        reason: 'pip reads showBgVideo, not the display target');
    bg.set(bg.state.copyWith(showBgVideo: true));
    expect(bg.state.bgPictureShown, isTrue);
  });
}
