import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/bg_seek_link.dart';
import 'package:iris/features/background_playback/services/background_sync_logic.dart';

/// 副音 × scrub-drag cooperation: the policy is derived purely from the link
/// axes, and the drag stands the position mirror down regardless of policy.
void main() {
  group('resolveBgScrubPolicy', () {
    test('disabled pair never participates', () {
      expect(
        resolveBgScrubPolicy(
            enabled: false, link: BgSeekLink.linked, level: BgLockLevel.high),
        BgScrubPolicy.none,
      );
    });

    test('independent link never participates', () {
      expect(
        resolveBgScrubPolicy(
            enabled: true,
            link: BgSeekLink.independent,
            level: BgLockLevel.high),
        BgScrubPolicy.none,
      );
    });

    test('linked + low is pause-only (resume 副音 at its own position)', () {
      expect(
        resolveBgScrubPolicy(
            enabled: true, link: BgSeekLink.linked, level: BgLockLevel.low),
        BgScrubPolicy.pauseBgFollows,
      );
    });

    test('linked + high follows the drag AND must land aligned', () {
      expect(
        resolveBgScrubPolicy(
            enabled: true, link: BgSeekLink.linked, level: BgLockLevel.high),
        BgScrubPolicy.followWithProgress,
      );
    });
  });

  group('resolveBgMirrorAction standDown', () {
    BgMirrorAction decide({required bool standDown}) => resolveBgMirrorAction(
          enabled: true,
          positionSync: true,
          standDown: standDown,
          bgIsMaster: false,
          fgJump: true,
          bgJump: false,
          fgSystemSeekLanding: false,
          bgSystemSeekLanding: false,
          pendingStep: false,
          mirrorStep: false,
          lockOffsetReady: true,
        );

    test('a scrub drag suppresses the fg-jump mirror (no bg dragging)', () {
      expect(decide(standDown: true), BgMirrorAction.none);
    });

    test('the release edge mirrors again (one-shot alignment)', () {
      expect(decide(standDown: false), BgMirrorAction.fgDrivesBg);
    });
  });

  group('post-drag settled samples', () {
    BgMirrorAction settled() => resolveBgMirrorAction(
          enabled: true,
          positionSync: true,
          standDown: false,
          bgIsMaster: false,
          fgJump: false,
          bgJump: false,
          fgSystemSeekLanding: false,
          bgSystemSeekLanding: false,
          pendingStep: false,
          mirrorStep: false,
          lockOffsetReady: true,
        );

    test('a settled sample never corrects on its own', () {
      // ADR 0028: the tick no longer re-anchors or seeks; a long hold is
      // recovered by the one-shot stall resync, not by the mirror action.
      expect(settled(), BgMirrorAction.none);
    });

    test('a long hold is resynced once by the stall latch', () {
      final first = nextStallResync(
        latch: false,
        settled: true,
        driftMs: 30000,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(first.resync, isTrue);
      final second = nextStallResync(
        latch: first.latch,
        settled: true,
        driftMs: 30000,
        pendingStep: false,
        lockOffsetReady: true,
      );
      expect(second.resync, isFalse);
    });
  });
}
