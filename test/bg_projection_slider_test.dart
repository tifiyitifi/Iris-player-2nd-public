import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/bg_projected_slider.dart';
import 'package:iris/features/background_playback/view/bg_projection_scope.dart';
import 'package:iris/features/background_playback/view/player_control_target_scope.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/player.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

import 'helpers/sqlite3_loader.dart';

/// P0/P5: the parked projection is a SLIDER concern. The slider shows what 副音
/// would play at the current foreground moment, previews a drag and commits
/// once on release - while everything else in the controls keeps the
/// foreground view (gestures, the jump dialog, the subtitle/audio menus).
FileItem _f(String key) =>
    FileItem(name: key, uri: 'file:///$key', path: <String>[key]);

MediaPlayer _fgPlayer() => MediaPlayer(
      isInitializing: false,
      isPlaying: true,
      externalSubtitles: const [],
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 10),
      buffer: Duration.zero,
      width: 0,
      height: 0,
      saveProgress: () async {},
      play: () async {},
      pause: () async {},
      backward: (_) async {},
      forward: (_) async {},
      stepBackward: () async {},
      stepForward: () async {},
      seek: (_) async {},
    );

/// Two 40 s files: a foreground moment of 50 s projects onto file 1 at 10 s.
BgProjection _naturalProjection() => BgProjection.project(
      timeline: BgQueueTimeline(const [40000, 40000]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 50000,
    );

class _HookHost extends HookWidget {
  const _HookHost({required this.onBuild});

  final void Function(BuildContext context, BgProjectedSliderView? view)
      onBuild;

  @override
  Widget build(BuildContext context) {
    final view = useBgProjectedSliderView(context);
    onBuild(context, view);
    return const SizedBox.shrink();
  }
}

Widget _harness({
  required ValueListenable<BgProjection?> projection,
  required MediaPlayer foreground,
  required Widget child,
}) {
  return InheritedProvider<StoreLocator>.value(
    value: StoreLocator(),
    startListening: (InheritedContext<StoreLocator?> e, StoreLocator value) {
      final sub = value.changes.listen((_) => e.markNeedsNotifyDependents());
      return sub.cancel;
    },
    lazy: false,
    child: Provider<MediaPlayer>.value(
      value: foreground,
      child: BgProjectionScope(projection: projection, child: child),
    ),
  );
}

void main() {
  ensureSqlite3Loaded();
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });
  tearDownAll(() => db.close());

  setUp(() async {
    useAppStore().set(useAppStore().state.copyWith(autoPlay: true));
    await useBackgroundPlaybackStore().initialized;
    await usePlayQueueStore().initialized;
    final bg = useBackgroundPlaybackStore();
    // Parked: the UI targets 副音, the engine is out of 作用范围.
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      controlTarget: ControlTarget.background,
      bgOutOfScope: true,
      bgExhausted: false,
      bgQueueEnded: false,
      queue: <FileItem>[_f('a'), _f('b')],
      currentIndex: 0,
    ));
  });

  tearDown(() {
    StoreLocator().delete(BackgroundPlaybackStore);
    StoreLocator().delete(UnifiedPlayQueueStore);
    StoreLocator().delete(AppStore);
  });

  testWidgets('the bg slider shows the projection, not the engine position',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: _HookHost(onBuild: (_, v) => view = v),
    ));
    await tester.pumpAndSettle();

    expect(view, isNotNull);
    expect(view!.position, const Duration(seconds: 10),
        reason: 'the projected file local ms, not the parked engine');
    expect(view!.duration, const Duration(seconds: 40),
        reason: 'the projected file duration');
  });

  testWidgets('a projected seek commits through the lock target once',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    final bg = useBackgroundPlaybackStore();
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: _HookHost(onBuild: (_, v) => view = v),
    ));
    await tester.pumpAndSettle();

    await view!.seek(const Duration(seconds: 4));
    await tester.pump();
    expect(bg.state.lockSeekSeq, 0, reason: 'a drag tick never commits');
    expect(view!.position, const Duration(seconds: 4), reason: 'preview');

    await view!.finishSeek(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(bg.state.lockSeekSeq, 1);
    expect(bg.state.currentIndex, 1);
    expect(bg.state.lockSeekTargetMs, 4000);
  });

  testWidgets('a projected seek re-pins the offset so the bar does not spring back',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    final bg = useBackgroundPlaybackStore();
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: _HookHost(onBuild: (_, v) => view = v),
    ));
    await tester.pumpAndSettle();

    await view!.finishSeek(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    // fg anchor 50000, target virtual 40000 + 4000 = 44000 -> offset 6000.
    expect(bg.state.alignVirtualOffsetMs, 6000);
    expect(bg.state.alignOffsetMs, 46000,
        reason: 'file-local = virtual offset + the file prefix');
  });

  testWidgets('the thumb follows the projection again after a committed seek',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    // Rebuild on every projection publish, like the runtime's tick does.
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: ValueListenableBuilder<BgProjection?>(
        valueListenable: projection,
        builder: (_, __, ___) => _HookHost(onBuild: (_, v) => view = v),
      ),
    ));
    await tester.pumpAndSettle();

    await view!.finishSeek(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(view!.position, const Duration(seconds: 4),
        reason: 'the drop point holds until the projection republishes');

    // The runtime publishes the re-pinned landing: fg 50 s maps onto the
    // second file at 4 s (offset 6 s).
    projection.value = BgProjection.project(
      timeline: BgQueueTimeline(const [40000, 40000]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 6000,
      repeat: Repeat.all,
      fgMs: 50000,
    );
    await tester.pumpAndSettle();
    expect(view!.position, const Duration(seconds: 4));

    // The foreground keeps playing: the bar must follow it, not freeze on the
    // drop point (the 「drag and the thumb stays put」 bug).
    projection.value = BgProjection.project(
      timeline: BgQueueTimeline(const [40000, 40000]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 6000,
      repeat: Repeat.all,
      fgMs: 55000,
    );
    await tester.pumpAndSettle();
    expect(view!.position, const Duration(seconds: 9));
  });

  testWidgets('a cancelled preview hands the thumb back to the projection',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    final bg = useBackgroundPlaybackStore();
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: ValueListenableBuilder<BgProjection?>(
        valueListenable: projection,
        builder: (_, __, ___) => _HookHost(onBuild: (_, v) => view = v),
      ),
    ));
    await tester.pumpAndSettle();

    await view!.seek(const Duration(seconds: 4));
    await tester.pump();
    expect(view!.position, const Duration(seconds: 4), reason: 'preview');

    // The drag was cancelled: nothing was committed, so the projection owns
    // the thumb again instead of a frozen preview.
    await view!.cancelSeek();
    await tester.pump();
    expect(view!.position, const Duration(seconds: 10));
    expect(bg.state.lockSeekSeq, 0);
  });

  testWidgets('a drag keeps owning the thumb while the projection moves',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: ValueListenableBuilder<BgProjection?>(
        valueListenable: projection,
        builder: (_, __, ___) => _HookHost(onBuild: (_, v) => view = v),
      ),
    ));
    await tester.pumpAndSettle();

    await view!.seek(const Duration(seconds: 4));
    await tester.pump();
    projection.value = BgProjection.project(
      timeline: BgQueueTimeline(const [40000, 40000]),
      currentIndex: 0,
      currentLocalMs: 0,
      offsetMs: 0,
      repeat: Repeat.all,
      fgMs: 51000,
    );
    await tester.pumpAndSettle();
    expect(view!.position, const Duration(seconds: 4),
        reason: 'a drag in flight owns the thumb');
  });

  testWidgets('a mapped span displays but does not retarget the engine',
      (tester) async {
    final mapped = BgProjection(
      timeline: BgQueueTimeline(const [40000, 40000]),
      currentIndex: 0,
      currentLocalMs: 0,
      currentVirtualMs: 0,
      fgMs: 50000,
      mapping: null,
      target: const BgMappedTarget(
        storageId: 's1',
        path: 'x.mp4',
        localMs: 1000,
      ),
      continuation: null,
      exhausted: false,
      rows: const [],
    );
    final projection = ValueNotifier<BgProjection?>(mapped);
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: _fgPlayer(),
      child: _HookHost(onBuild: (_, v) => view = v),
    ));
    await tester.pumpAndSettle();

    expect(view, isNull,
        reason: 'a mapped span has no duration: the player view stands in');
  });

  testWidgets('a parked pair never overrides the controls with the projection',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_naturalProjection());
    addTearDown(projection.dispose);
    final fg = _fgPlayer();
    late MediaPlayer shown;
    await tester.pumpWidget(_harness(
      projection: projection,
      foreground: fg,
      child: BackgroundTargetMediaScope(
        child: Builder(builder: (context) {
          shown = context.read<MediaPlayer>();
          return const SizedBox.shrink();
        }),
      ),
    ));
    await tester.pumpAndSettle();

    expect(identical(shown, fg), isTrue,
        reason: 'the parked projection is slider-local: gestures, the jump '
            'dialog and the subtitle/audio menus keep the foreground view');
  });
}
