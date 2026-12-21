import 'dart:math' as m;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/services/background_lock_mapping.dart';
import 'package:iris/features/background_playback/services/bg_projection.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/bg_projected_slider.dart';
import 'package:iris/features/background_playback/view/bg_projection_scope.dart';
import 'package:iris/features/phone/one_handed_scrubber/view/phone_ring_dial_scrubber.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/player.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;
import 'package:iris/store/use_scrub_drag_store.dart';
import 'package:provider/provider.dart';

/// The parked projection replaces the dial's DISPLAYED axis and commit
/// surface, so every seek the drag issues must go through the projection -
/// never the foreground player that happens to sit under the parked pair.
FileItem _f(String key) =>
    FileItem(name: key, uri: 'file:///$key', path: <String>[key]);

class _Rec {
  final List<Duration> seeks = <Duration>[];
  int pauses = 0;
  int plays = 0;

  MediaPlayer player({
    required Duration position,
    required Duration duration,
  }) {
    return MediaPlayer(
      isInitializing: false,
      isPlaying: false,
      externalSubtitles: const [],
      position: position,
      duration: duration,
      buffer: Duration.zero,
      width: 16,
      height: 9,
      saveProgress: () async {},
      play: () async => plays++,
      pause: () async => pauses++,
      backward: (int s) async {},
      forward: (int s) async {},
      stepBackward: () async {},
      stepForward: () async {},
      seek: (Duration t) async => seeks.add(t),
    );
  }
}

/// One 60 s background file; the foreground moment is 30 s in.
BgProjection _projection() => BgProjection.project(
      timeline: BgQueueTimeline(const [60000]),
      currentIndex: 0,
      currentLocalMs: 30000,
      offsetMs: 0,
      repeat: Repeat.none,
      fgMs: 30000,
    );

Widget _harness(
  _Rec rec,
  ValueListenable<BgProjection?> projection, {
  Duration playerPosition = const Duration(minutes: 5),
  Duration playerDuration = const Duration(minutes: 30),
}) {
  return StoreScope(
    child: Provider<MediaPlayer>.value(
      value: rec.player(
        position: playerPosition,
        duration: playerDuration,
      ),
      child: BgProjectionScope(
        projection: projection,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 210,
                child: PhoneRingDialScrubber(
                  showControl: () {},
                  color: Colors.white,
                  isLeftHanded: false,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Offset _clockPoint(Offset center, double radius, double clockDeg) {
  final double rad = clockDeg * m.pi / 180 - m.pi / 2;
  return center + Offset(radius * m.cos(rad), radius * m.sin(rad));
}

Offset _ringCenter(WidgetTester tester) {
  for (final Element e in find
      .descendant(
        of: find.byType(PhoneRingDialScrubber),
        matching: find.byType(GestureDetector),
      )
      .evaluate()) {
    final RenderBox rb = e.renderObject! as RenderBox;
    if ((rb.size.width - rb.size.height).abs() < 0.01 && rb.size.width > 100) {
      return (rb.localToGlobal(Offset.zero) & rb.size).center;
    }
  }
  throw StateError('ring dial square not found');
}

/// Hosts the projected slider view and exposes the latest value.
class _ViewHost extends HookWidget {
  const _ViewHost({required this.capture});

  final ValueChanged<BgProjectedSliderView?> capture;

  @override
  Widget build(BuildContext context) {
    capture(useBgProjectedSliderView(context));
    return const SizedBox();
  }
}

/// Parks the pair (UI target 副音, out of 作用范围) on the CURRENT store.
///
/// Runs after a pump on purpose: the store's load flushes with the frames, and
/// a set before it finishes would be overwritten by the loaded state.
Future<void> _park(WidgetTester tester) async {
  final bg = useBackgroundPlaybackStore();
  await tester.pumpAndSettle();
  // Parked: the UI targets 副音, the pair is out of 作用范围, so the
  // projection (not the engine view) is what the dial displays.
  bg.set(bg.state.copyWith(
    enabled: true,
    gateOpen: true,
    controlTarget: ControlTarget.background,
    bgOutOfScope: true,
    bgExhausted: false,
    bgQueueEnded: false,
    queue: <FileItem>[_f('a')],
    currentIndex: 0,
    lockSeekSeq: 0,
  ));
  await tester.pumpAndSettle();
}

/// Pumps the dial and parks the pair.
///
/// The stores are configured AFTER the pump on purpose: a [StoreScope] owns
/// the store locator and disposes it when the widget tree goes away, so
/// touching stores from `setUp` would race that pending async disposal.
Future<void> _pumpParked(
  WidgetTester tester,
  _Rec rec,
  ValueListenable<BgProjection?> projection, {
  Duration playerPosition = const Duration(minutes: 5),
  Duration playerDuration = const Duration(minutes: 30),
}) async {
  await tester.pumpWidget(_harness(
    rec,
    projection,
    playerPosition: playerPosition,
    playerDuration: playerDuration,
  ));
  await _park(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  testWidgets(
      'a drag on the projected dial previews instead of seeking the foreground',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_projection());
    addTearDown(projection.dispose);
    final rec = _Rec();
    await _pumpParked(tester, rec, projection);

    final Offset center = _ringCenter(tester);
    final TestGesture gesture =
        await tester.startGesture(_clockPoint(center, 79.5, 28.7));
    await tester.pump();
    // Two moves: the first arms the relative session, the second changes the
    // preview (and is the tick that used to seek the foreground).
    await gesture.moveTo(_clockPoint(center, 79.5, 120));
    await tester.pump();
    expect(useScrubDragStore().state.isScrubbing, isTrue,
        reason: 'the drag must own a scrub session');
    await gesture.moveTo(_clockPoint(center, 79.5, 200));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(rec.seeks, isEmpty,
        reason: 'the live ticks belong to the projection preview');
    expect(rec.pauses, 0,
        reason: 'the projected drag must not pause the foreground player');
    // The release committed through the projection's lock target.
    expect(useBackgroundPlaybackStore().state.lockSeekSeq, 1);
  });

  testWidgets('cancelSeek hands the thumb back after an uncommitted preview',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_projection());
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    await tester.pumpWidget(StoreScope(
      child: BgProjectionScope(
        projection: projection,
        child: MaterialApp(
          home: Scaffold(
            body: _ViewHost(capture: (v) => view = v),
          ),
        ),
      ),
    ));
    await _park(tester);

    expect(view!.position, const Duration(seconds: 30));
    await view!.seek(const Duration(seconds: 40));
    await tester.pump();
    expect(view!.position, const Duration(seconds: 40),
        reason: 'the drag preview owns the thumb');

    await view!.cancelSeek();
    await tester.pump();
    expect(view!.position, const Duration(seconds: 30),
        reason: 'an uncommitted preview must not outlive the gesture');
    expect(useBackgroundPlaybackStore().state.lockSeekSeq, 0);
  });

  testWidgets('a refused commit drops the preview', (tester) async {
    final projection = ValueNotifier<BgProjection?>(_projection());
    addTearDown(projection.dispose);
    BgProjectedSliderView? view;
    await tester.pumpWidget(StoreScope(
      child: BgProjectionScope(
        projection: projection,
        child: MaterialApp(
          home: Scaffold(
            body: _ViewHost(capture: (v) => view = v),
          ),
        ),
      ),
    ));
    await _park(tester);
    expect(view!.position, const Duration(seconds: 30));

    final bg = useBackgroundPlaybackStore();
    // The runtime turns off between the drag and the release, so the commit
    // cannot land. No pump: the captured view is the one the user dragged.
    bg.set(bg.state.copyWith(enabled: false));
    await view!.finishSeek(const Duration(seconds: 40));
    bg.set(bg.state.copyWith(enabled: true));
    await tester.pump();

    expect(bg.state.lockSeekSeq, 0, reason: 'nothing landed');
    expect(view!.position, const Duration(seconds: 30),
        reason: 'the thumb must not stay on a landing that never happened');
  });

  testWidgets('the random corner is gated by the projected duration',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(_projection());
    addTearDown(projection.dispose);
    final rec = _Rec();
    // Foreground file is under the 10 s random threshold; the projected one
    // is a full minute. The gate must read the DISPLAYED axis.
    await _pumpParked(
      tester,
      rec,
      projection,
      playerPosition: const Duration(seconds: 2),
      playerDuration: const Duration(seconds: 5),
    );

    await tester.tap(find.byIcon(Icons.casino_outlined));
    await tester.pump();

    expect(useBackgroundPlaybackStore().state.lockSeekSeq, 1,
        reason: 'the random jump committed through the projection');
    expect(rec.seeks, isEmpty);
  });

  testWidgets('an unknown duration never drags on the 1 ms geometry fallback',
      (tester) async {
    final projection = ValueNotifier<BgProjection?>(null);
    addTearDown(projection.dispose);
    final rec = _Rec();
    await _pumpParked(
      tester,
      rec,
      projection,
      playerPosition: Duration.zero,
      playerDuration: Duration.zero,
    );

    final Offset center = _ringCenter(tester);
    final TestGesture gesture =
        await tester.startGesture(_clockPoint(center, 79.5, 28.7));
    await tester.pump();
    await gesture.moveTo(_clockPoint(center, 79.5, 120));
    await tester.pump();
    await gesture.moveTo(_clockPoint(center, 79.5, 200));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(rec.seeks, isEmpty,
        reason: 'live/unknown media has no seekable axis');
    expect(useScrubDragStore().state.isScrubbing, isFalse);
  });
}
