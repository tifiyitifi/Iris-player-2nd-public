import 'package:flutter/material.dart';
import 'package:iris/features/background_playback/background_playback_gate.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/engine/background_scope_logic.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/model/enum/bg_apply_scope.dart';
import 'package:iris/features/background_playback/model/enum/bg_reactivate_mode.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/services/current_foreground_media_key.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/fake_cut/core/fake_cut_background_scope.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/player.dart';
import 'package:iris/store/warning_dialogs.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/widgets/dialogs/show_confirm_suppressible_dialog.dart';
import 'package:iris/widgets/dialogs/show_message_dialog.dart';
import 'package:provider/provider.dart';

/// Launch / refresh / stop entry points of 副音播放 (control-bar menu + float
/// panel + the auto-enable observer).
abstract final class BackgroundPlaybackActions {
  /// The COMPLETE candidate pool, including the foreground's own file.
  ///
  /// This is what a bg QUEUE holds. The foreground's file is a legitimate
  /// member: the point of the 音库 is that a video the user just watched and
  /// liked can be tagged as a 副音 source for the videos that come AFTER it —
  /// 「看完 A 觉得不错, 顺手打上音库, 之后 B/C/D 就用 A 的音频当副音」. Dropping
  /// A from the list at the moment it is tagged would make that gesture
  /// permanently invisible, and the tag would only take effect on some later
  /// re-resolve.
  ///
  /// The same-file guard therefore does NOT belong here. It is a rule about
  /// WHICH file may play RIGHT NOW, and it lives in the selection paths
  /// ([BackgroundQueueLogic.pickStartIndex], `step`, `jumpTo`) — never in the
  /// listing.
  ///
  /// The raw pool comes from the ACTIVE background scenario (definition, sort,
  /// shuffle, dedup and excludes all scenario-owned); the per-entry pairing
  /// decides which scenario that is. Its default definition is one tag source
  /// (the reserved 「副音备选」tag).
  static Future<BgQueueWindow> resolveCandidateWindow({
    int? around,
    FileItem? aroundFile,
  }) =>
      BackgroundScenarioPool.shared
          .window(around: around, aroundFile: aroundFile);

  /// Candidates that can be handed to a queue AND played right now, or null
  /// when nothing qualifies.
  ///
  /// The start-time contract: a launch needs at least one candidate that is not
  /// the foreground's own file, otherwise the "no candidates" message is the
  /// honest answer. The returned WINDOW is still the full page, so the queue
  /// the launch builds keeps A for the next foreground — only the null case is
  /// filtered.
  static Future<BgQueueWindow?> resolveCandidates({
    int? around,
    FileItem? aroundFile,
  }) async {
    final window =
        await resolveCandidateWindow(around: around, aroundFile: aroundFile);
    if (window.files.isEmpty) return null;
    if (!hasPlayableCandidate(window.files)) return null;
    return window;
  }

  /// Whether at least one entry of [candidates] may play against the current
  /// foreground (the same-file guard, honouring `allowSameFgBgFile`).
  static bool hasPlayableCandidate(List<FileItem> candidates) {
    final fgKey = excludedForegroundKey();
    if (fgKey == null) return candidates.isNotEmpty;
    for (final f in candidates) {
      if (backgroundMediaKey(f) != fgKey) return true;
    }
    return false;
  }

  /// Starts 副音 from a resolved candidate list.
  ///
  /// [applyScope] records the 作用范围 of this run; [anchorKey] is the media a
  /// non-`all` run applies to. [focusControl] is left null so
  /// [BackgroundPlaybackState.autoFocusControl] decides; pass an explicit value
  /// only to override that preference for one call site. [autoplay] is the
  /// foreground's live transport for auto-start callers, so a paused video is
  /// never force-resumed by 副音.
  static Future<void> startWithCandidates(
    List<FileItem> candidates, {
    BgQueueWindow? window,
    required bool replace,
    BgApplyScope? applyScope,
    String? anchorKey,
    bool? focusControl,
    bool autoplay = true,
  }) async {
    final store = useBackgroundPlaybackStore();
    if (replace) {
      await store.replaceQueue(candidates, window: window);
      // A refresh (no explicit scope/anchor) must NOT drop the run's 仅当前
      // anchor: 作用范围 decides WHICH fg the run applies to, and silently
      // clearing it turned the quick-bar「对当前」off and let 副音 keep playing
      // across a media switch. Only an explicit scope change re-anchors.
      if (applyScope != null) {
        await store.setApplyScope(applyScope);
        store.setScopeAnchor(
          applyScope == BgApplyScope.all ? null : anchorKey,
        );
      }
      return;
    }
    await store.enableWithQueue(
      candidates,
      window: window,
      applyScope: applyScope,
      anchorKey: anchorKey,
      // Forward null so the store applies its `autoFocusControl` preference —
      // passing `false` here silently disabled the whole auto-switch.
      focusControl: focusControl,
      autoplay: autoplay,
    );
  }

  /// The foreground player's live transport, or `true` when unavailable.
  ///
  /// Activation paths seed `bgAutoPlay` from this: the gate is a permission,
  /// not a play command, so a paused foreground must stay paused.
  static bool _foregroundPlaying(BuildContext context) {
    if (!context.mounted) return true;
    try {
      return context.read<MediaPlayer>().isPlaying;
    } catch (_) {
      return true;
    }
  }

  /// Starts 副音 under [scope], explaining what to do when there are no
  /// candidates yet. When 副音 already runs this only re-anchors the run.
  static Future<void> startForScope(
    BuildContext context,
    BgApplyScope scope,
  ) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (!BackgroundPlaybackGate.enabled) {
      final t = getLocalizations(context);
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_gate_meta_body,
        type: MessageDialogType.info,
      );
      return;
    }
    final store = useBackgroundPlaybackStore();
    // Scope anchor: the 作用范围 identity (whole virtual video under
    // wholeVirtual), never a bare physical block — otherwise the anchor and the
    // scope observer would disagree on every VM block switch.
    final anchor =
        scope == BgApplyScope.all ? null : currentScopeKey();
    // 虚拟剪播: the media on screen owns a fake timeline, so 副音 cannot sound
    // against it right now — whatever the scope. Refusing here (rather than
    // silently starting a track that the scope observer would pause on the next
    // rebuild) keeps the press honest; every other media is unaffected.
    if (fakeCutBlocksBackgroundNow(anchor ?? currentScopeKey())) {
      final t = getLocalizations(context);
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_blocked_by_fake_cut_body,
        type: MessageDialogType.info,
      );
      return;
    }
    if (store.state.enabled) {
      // Already running: the scope switch only re-anchors the run — EXCEPT
      // when it (re-)applies to the CURRENT foreground ("对当前视频使用副音"):
      // that is an explicit "start bg for THIS fg", so clear the old queue
      // progress and re-align instead of continuing mid-queue.
      await store.setApplyScope(scope);
      store.setScopeAnchor(anchor);
      if (scope != BgApplyScope.all && anchor != null) {
        store.restartForCurrent();
      }
      return;
    }
    final t = getLocalizations(context);
    // Capture the live transport BEFORE the async candidate resolve (a context
    // read across an async gap is forbidden; a mid-resolve fg change is
    // reconciled by the transport mirror anyway).
    final bool fgPlaying = _foregroundPlaying(context);
    final window = await resolveCandidates();
    if (window == null) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_no_candidates_body,
        type: MessageDialogType.info,
      );
      return;
    }
    await startWithCandidates(
      window.files,
      window: window,
      replace: false,
      applyScope: scope,
      anchorKey: anchor,
      // Explicit start still respects the live transport: a paused video is
      // never force-resumed by 副音.
      autoplay: fgPlaying,
    );
    // First explicit activation: explain that the controls (and the blue frame)
    // now belong to 副音. Suppressible from the warning settings.
    if (!context.mounted) return;
    await _notifyAutoControl(context);
  }

  /// Starts 副音 under the persisted 作用范围 (quick-bar power switch ON).
  static Future<void> startForCurrentScope(BuildContext context) =>
      startForScope(context, useBackgroundPlaybackStore().state.applyScope);

  /// Quick-bar gate — the activation switch of 副音 for the media playing now.
  ///
  /// The ACTIVATION ([BackgroundPlaybackState.gateOpen]) is independent of the
  /// transport (`bgAutoPlay`): a user pause never cancels it, so the gate keeps
  /// its active state while bg sits paused — and the next press deactivates
  /// instead of resuming.
  /// - activated → **explicit deactivation** ([BackgroundPlaybackStore.stopGate]):
  ///   bg stops, the gate latches closed (no scope auto-resume/auto-start until
  ///   reopened), the fg↔bg pair runs as fully independent, and the shared
  ///   controls + the picture return to the FOREGROUND. The queue, anchor and
  ///   the warm engine all survive.
  /// - deactivated → opens the gate for the current foreground: arms the run
  ///   when the feature was off, resolves candidates when the queue is empty,
  ///   then honors [BgReactivateMode] under 「仅当前」 (same bg / next bg).
  ///
  /// The gate is scoped to the media playing NOW, so 「仅当前」 decides what a
  /// press means: for a media the run does not apply to, a press ACTIVATES
  /// (anchors here) instead of latching the whole run closed — otherwise a
  /// mere media switch would leave the button offering to kill a run the user
  /// never touched.
  ///
  /// This is deliberately NOT the subsystem power switch: turning it off never
  /// disables the feature or releases the engine — that lives in the 副音 menu
  /// ([setFeatureEnabled] / [releaseResources]).
  static Future<void> toggleGateForCurrent(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final t = getLocalizations(context);
    if (!BackgroundPlaybackGate.enabled) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_gate_meta_body,
        type: MessageDialogType.info,
      );
      return;
    }
    final store = useBackgroundPlaybackStore();
    final fgKey = currentScopeKey();
    if (fgKey == null || fgKey.isEmpty) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_no_current_media_body,
        type: MessageDialogType.info,
      );
      return;
    }
    // 虚拟剪播: the cut owns the timeline, so there is nothing to open 副音 onto for
    // THIS media. The run stays exactly as it is (paused by the scope observer)
    // and resumes on its own once the foreground leaves the cut.
    if (fakeCutBlocksBackgroundNow(fgKey)) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_blocked_by_fake_cut_body,
        type: MessageDialogType.info,
      );
      return;
    }
    // Capture the live transport BEFORE any async gap: the gate seeds
    // bgAutoPlay from it, and a context read after an await is forbidden (the
    // transport mirror reconciles any change during the resolve).
    final bool fgPlaying = _foregroundPlaying(context);
    // Activated FOR THIS MEDIA → explicit deactivation (the same intent as the
    // bg stop button), even when bg is user-paused: a pause never cancels the
    // activation, so a second press always means "turn it off".
    //
    // The SAME two conditions the quick bar renders its glyph from, so the icon
    // and the press can never disagree: the stored pair state
    // ([BackgroundPlaybackState.bgPairInEffect] — nothing was handed back) AND the
    // pure 作用范围 verdict for the media on screen (`resolveApplyToCurrent`,
    // which unlike the observer's cached `bgOutOfScope` is right on the first
    // frame of a media switch). A run that has been handed back — exhausted after
    // 副音播完, walked off the end of its queue, or outside the scope under 智能 /
    // 仅当前 — is NOT active here: the press goes on to ACTIVATE for this media
    // (openGate clears those latches and re-anchors) instead of latching the whole
    // run shut.
    if (store.state.bgPairInEffect &&
        resolveApplyToCurrent(
          enabled: store.state.enabled,
          applyScope: store.state.applyScope,
          anchorKey: store.state.scopeAnchorKey,
          offMediaKeys: store.state.bgOffMediaKeys,
          fgKey: fgKey,
        )) {
      store.stopGate();
      return;
    }
    // The re-activation mode only advances an ALREADY LOADED track; a fresh
    // open (no current file) must land on the queue head, never skip it.
    final bool hadCurrent = store.state.currentIndex >= 0;
    BgQueueWindow? fresh;
    if (store.state.queue.isEmpty || !hadCurrent) {
      fresh = await resolveCandidates();
      if (fresh == null) {
        await showMessageDialog(
          navigator,
          title: t.menu_background_playback,
          message: t.bg_no_candidates_body,
          type: MessageDialogType.info,
        );
        return;
      }
    }
    // Arm ONLY once activation can actually proceed: a failed resolve above
    // must not silently turn the feature on as a side effect.
    if (!store.state.enabled) {
      store.armRunStopped();
    }
    if (fresh != null) {
      await store.replaceQueue(fresh.files, window: fresh);
    }
    final bool stepForward = hadCurrent &&
        store.state.applyScope == BgApplyScope.currentOnly &&
        store.state.bgReactivateMode == BgReactivateMode.nextBg;
    // The gate is a PERMISSION, not a play command: seed the transport from the
    // foreground's live state, so activating while the video is paused opens
    // the gate but never force-resumes the pair (the transport mirror owns the
    // later resume when the user plays the video).
    await store.openGate(
      mediaKey: fgKey,
      stepForward: stepForward,
      autoplay: fgPlaying,
    );
    if (!context.mounted) return;
    await _notifyAutoControl(context);
  }

  /// 副音-menu feature switch: ON arms the run (enabled, stopped — no auto-play
  /// until a gate press or a scope transition), OFF fully disables it. Distinct
  /// from the quick-bar gate and from [releaseResources] (which drops the warm
  /// engine too).
  static Future<void> setFeatureEnabled(bool enabled) async {
    if (!BackgroundPlaybackGate.enabled) return;
    final store = useBackgroundPlaybackStore();
    if (enabled) {
      store.armRunStopped();
    } else {
      await store.disable();
    }
  }

  /// 副音-menu "彻底关闭后台": stop the run AND drop the warm secondary engine so
  /// its native resources are released. Re-arm with [reenableSupport].
  static Future<void> releaseResources() async {
    final store = useBackgroundPlaybackStore();
    await store.disable();
    await store.setKeepWarmPlayer(false);
    // The engine stays resident for the session by default, so turning the
    // preference off is not enough: publish the explicit release.
    await store.releaseEngine();
  }

  /// 副音-menu "重新开启副音支持": rebuild the warm engine WITHOUT playing
  /// anything — the next enable is instant and the current media is untouched.
  static Future<void> reenableSupport() async {
    await useBackgroundPlaybackStore().setKeepWarmPlayer(true);
  }

  /// Smart-scope auto-start: the foreground media has a saved 副音 pairing, so
  /// 副音 starts for it without the user asking. Never steals the controls
  /// (that is reserved for explicit activation).
  ///
  /// [autoplay] is the foreground's live transport from the scope observer: an
  /// auto-start while the video is paused opens 副音 paused instead of
  /// force-resuming the pair.
  static Future<void> startForSavedMapping({bool autoplay = true}) async {
    if (!BackgroundPlaybackGate.enabled) return;
    // 虚拟剪播: a cut media has no 副音 pairing to honor (the observer already
    // pauses instead of reaching `startBg`, this is the belt-and-braces path).
    if (fakeCutBlocksBackgroundNow(currentScopeKey())) return;
    final store = useBackgroundPlaybackStore();
    // An explicit gate stop must never be undone by a saved-pairing auto-start.
    if (!store.state.gateOpen) return;
    if (store.state.enabled) {
      // Already running: re-anchor to the media that owns the saved mapping and
      // restart its ALIGNMENT. The 副音 QUEUE position is kept: the two runtimes
      // are two independent normal players, so an automatic re-pairing must not
      // rewind the track the user was already hearing.
      store.applyToCurrent(
        currentScopeKey(),
        autoplay: autoplay,
        keepQueueProgress: true,
      );
      return;
    }
    final window = await resolveCandidates();
    if (window == null) return;
    await startWithCandidates(
      window.files,
      window: window,
      replace: false,
      applyScope: BgApplyScope.smart,
      anchorKey: currentScopeKey(),
      focusControl: false,
      autoplay: autoplay,
    );
  }

  /// Shows the "controls moved to 副音" notice once (第 3 轮追加需求).
  static Future<void> _notifyAutoControl(BuildContext context) async {
    final store = useBackgroundPlaybackStore();
    if (!store.state.autoFocusControl) return;
    if (store.state.controlTarget != ControlTarget.background) return;
    final t = getLocalizations(context);
    await showInfoSuppressibleDialog(
      context,
      warningId: kWarningBgAutoControl,
      title: t.bg_auto_control_title,
      message: t.bg_auto_control_body,
      // One-time notice: start with "don't show again" ticked. Restorable from
      // Settings → Warning dialogs.
      defaultDontAsk: true,
    );
  }

  /// Legacy More-menu entry (sealed behind
  /// [BackgroundPlaybackGate.legacyMoreMenuEntryEnabled] — sub_media §2).
  static Future<void> open(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (!BackgroundPlaybackGate.enabled) {
      final t = getLocalizations(context);
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_gate_meta_body,
        type: MessageDialogType.info,
      );
      return;
    }
    final store = useBackgroundPlaybackStore();
    if (store.state.enabled) return; // already running — panel is visible
    // 虚拟剪播: no 副音 for a cut. The panel is still reachable (the menu entry is
    // greyed, but a keyboard/menu path may land here) — say why.
    if (fakeCutBlocksBackgroundNow(currentScopeKey())) {
      final t = getLocalizations(context);
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_blocked_by_fake_cut_body,
        type: MessageDialogType.info,
      );
      return;
    }
    await _startFromCandidates(navigator, replace: false);
  }

  /// Drops the session 副音 candidate pool so the next read re-resolves.
  ///
  /// NOTE: the pool also re-resolves BY ITSELF whenever the rule fingerprint
  /// changes (id/enabled/kind/pinned/paths/...), so this is a safety net, not a
  /// requirement for the staged manager's edits — it matters for the rare edit
  /// the fingerprint does not cover (name/description only) and for callers
  /// that want to force a rebuild regardless. Never touches a running session.
  static void invalidateSourceRules() {
    if (!BackgroundPlaybackGate.enabled) return;
    BackgroundScenarioPool.shared.invalidate();
  }

  /// Float-panel / manager refresh: re-resolves candidates while playing,
  /// keeping the current file by key when it still exists.
  ///
  /// The pool is ALWAYS dropped so the next start resolves the latest rules;
  /// only a RUNNING session can be re-resolved for playback right now. When 副音
  /// is idle the press used to return silently (a dead button) — it now says so.
  static Future<void> refresh(BuildContext context) async {
    if (!BackgroundPlaybackGate.enabled) return;
    final store = useBackgroundPlaybackStore();
    final navigator = Navigator.of(context, rootNavigator: true);
    invalidateSourceRules();
    if (!store.state.enabled) {
      final t = getLocalizations(context);
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_source_refresh_idle_body,
        type: MessageDialogType.info,
      );
      return;
    }
    await _startFromCandidates(navigator, replace: true);
  }

  static Future<void> _startFromCandidates(
    NavigatorState navigator, {
    required bool replace,
  }) async {
    // Localize BEFORE any await (dialog survives async gaps).
    final t = getLocalizations(navigator.context);
    // 虚拟剪播: refreshing the candidate list must not restart 副音 against a cut.
    if (fakeCutBlocksBackgroundNow(currentScopeKey())) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_blocked_by_fake_cut_body,
        type: MessageDialogType.info,
      );
      return;
    }
    // A refresh REPLACES a live queue: resolve the new page around the file
    // that is PLAYING (index + key), never around the scenario's remembered
    // occurrence. A page that drops the current track makes `replaceQueue`
    // read `currentLeftPool`, which pauses the pair and jumps to the remembered
    // entry — 「立即更新」 silently stopped 副音 on a large pool.
    int? around;
    FileItem? aroundFile;
    if (replace) {
      final store = useBackgroundPlaybackStore();
      final int at = store.state.currentIndex;
      if (at >= 0 && at < store.state.queue.length) {
        around = store.state.queueWindowStart + at;
      }
      aroundFile = store.currentFile;
    }
    final window = await resolveCandidates(
      around: around,
      aroundFile: aroundFile,
    );
    if (window == null) {
      await showMessageDialog(
        navigator,
        title: t.menu_background_playback,
        message: t.bg_no_candidates_body,
        type: MessageDialogType.info,
      );
      return;
    }
    await startWithCandidates(window.files, window: window, replace: replace);
  }
}
