import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/background_sync_logic.dart';

/// Event-level sync (ADR 0028): a tick never issues a command. It may only
/// DETECT that one runtime stalled, and even then the pair is resynced at most
/// ONCE per stall.
void main() {
  group('resolveBgMirrorAction settled samples', () {
    BgMirrorAction resolve({
      bool enabled = true,
      bool positionSync = true,
      bool standDown = false,
      bool bgIsMaster = false,
      bool fgJump = false,
      bool bgJump = false,
      bool pendingStep = false,
      bool lockOffsetReady = true,
    }) =>
        resolveBgMirrorAction(
          enabled: enabled,
          positionSync: positionSync,
          standDown: standDown,
          bgIsMaster: bgIsMaster,
          fgJump: fgJump,
          bgJump: bgJump,
          fgSystemSeekLanding: false,
          bgSystemSeekLanding: false,
          pendingStep: pendingStep,
          mirrorStep: true,
          lockOffsetReady: lockOffsetReady,
        );

    test('a settled sample never drives either side once the offset is ready',
        () {
      expect(resolve(), BgMirrorAction.none);
      expect(resolve(bgIsMaster: true), BgMirrorAction.none);
    });

    test('the first settled sample still anchors the offset', () {
      expect(resolve(lockOffsetReady: false), BgMirrorAction.anchor);
    });

    test('a jump still maps through its own event', () {
      expect(resolve(fgJump: true), BgMirrorAction.fgDrivesBg);
      expect(resolve(bgJump: true, bgIsMaster: true),
          BgMirrorAction.bgDrivesFg);
    });

    test('a disabled or unlinked pair never mirrors', () {
      expect(resolve(enabled: false, fgJump: true), BgMirrorAction.none);
      expect(resolve(positionSync: false, fgJump: true), BgMirrorAction.none);
      expect(resolve(standDown: true, fgJump: true), BgMirrorAction.none);
    });
  });

  group('nextStallResync', () {
    test('a healthy pair never resyncs', () {
      final r = nextStallResync(
        latch: false,
        settled: true,
        driftMs: 100,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(r.resync, isFalse);
      expect(r.latch, isFalse);
    });

    test('a stalled follower is resynced once', () {
      final first = nextStallResync(
        latch: false,
        settled: true,
        driftMs: BackgroundSyncLogic.kStallResyncThresholdMs + 1,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(first.resync, isTrue);
      expect(first.latch, isTrue,
          reason: 'the latch records that this stall was already served');
    });

    test('the latch re-arms once the pair is back in sync', () {
      final back = nextStallResync(
        latch: true,
        settled: true,
        driftMs: 100,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(back.latch, isFalse);
      expect(back.resync, isFalse);

      // A NEW stall after that is served again.
      final again = nextStallResync(
        latch: back.latch,
        settled: true,
        driftMs: 5000,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(again.resync, isTrue);
    });

    test('a latched stall is left alone on later ticks', () {
      final r = nextStallResync(
        latch: true,
        settled: true,
        driftMs: 5000,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(r.resync, isFalse);
      expect(r.latch, isTrue);
    });

    test('a scrub drag never resyncs the pair', () {
      // The drag owns the foreground sample: its per-tick seeks are not user
      // position jumps and must never pull the Sub Audio timeline (LOCK-5).
      final r = nextStallResync(
        latch: false,
        settled: true,
        scrubbing: true,
        driftMs: BackgroundSyncLogic.kStallResyncThresholdMs + 1,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(r.resync, isFalse);
      expect(r.latch, isFalse, reason: 'a suppressed sample is not a stall');
    });

    test('a large gap is ignored before the offset is ready', () {
      final r = nextStallResync(
        latch: false,
        settled: true,
        driftMs: 5000,
        pendingStep: false,
        lockOffsetReady: false,
      );
      expect(r.resync, isFalse);
    });

    test('a pending step owns its landing', () {
      final r = nextStallResync(
        latch: false,
        settled: true,
        driftMs: 5000,
        pendingStep: true,
        lockOffsetReady: true,
      );
      expect(r.resync, isFalse);
    });

    test('a non-settled sample neither resyncs nor consumes the latch', () {
      final r = nextStallResync(
        latch: false,
        settled: false,
        driftMs: 5000,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(r.resync, isFalse);
      expect(r.latch, isFalse);
    });
  });

  group('bgMasterMaySeekFg (a resync never rewinds the video)', () {
    test('a resync may pull the follower forward', () {
      expect(
        bgMasterMaySeekFg(fromRealBgMove: false, fgTarget: 8000, fgMs: 5000),
        isTrue,
      );
      expect(
        bgMasterMaySeekFg(fromRealBgMove: false, fgTarget: 5000, fgMs: 5000),
        isTrue,
      );
    });

    test('a resync must never rewind the video', () {
      // 副音 still reports its head right after an activation whose alignment
      // seek has not landed: mapping that onto the video is `seek(0)`.
      expect(
        bgMasterMaySeekFg(fromRealBgMove: false, fgTarget: 0, fgMs: 5000),
        isFalse,
      );
      expect(
        bgMasterMaySeekFg(fromRealBgMove: false, fgTarget: -1200, fgMs: 5000),
        isFalse,
      );
    });

    test('a REAL 副音 move may rewind the video', () {
      expect(
        bgMasterMaySeekFg(fromRealBgMove: true, fgTarget: 0, fgMs: 5000),
        isTrue,
      );
    });
  });
}
