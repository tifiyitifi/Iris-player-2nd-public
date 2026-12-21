import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/engine/bg_transport_hold.dart';
import 'package:iris/features/background_playback/model/background_playback_state.dart';
import 'package:iris/features/background_playback/model/domain/media_ratio.dart';
import 'package:iris/features/background_playback/model/domain/segment_edit_draft.dart';
import 'package:iris/features/background_playback/model/enum/align_ring_assignment.dart';
import 'package:iris/features/background_playback/model/enum/bg_align_default.dart';
import 'package:iris/features/background_playback/model/enum/bg_align_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_apply_scope.dart';
import 'package:iris/features/background_playback/model/enum/bg_cross_action.dart';
import 'package:iris/features/background_playback/model/enum/bg_exhausted_action.dart';
import 'package:iris/features/background_playback/model/enum/bg_gate_stop_behavior.dart';
import 'package:iris/features/background_playback/model/enum/bg_pip_anchor.dart';
import 'package:iris/features/background_playback/model/enum/bg_quick_bar_align.dart';
import 'package:iris/features/background_playback/model/enum/bg_quick_panel.dart';
import 'package:iris/features/background_playback/model/enum/bg_queue_sync_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_reactivate_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_seek_link.dart';
import 'package:iris/features/background_playback/model/enum/bg_split_axis.dart';
import 'package:iris/features/background_playback/model/enum/bg_step_mode.dart';
import 'package:iris/features/background_playback/model/enum/bg_sticky_consume.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/model/enum/bg_vm_scope_mode.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/model/enum/ratio_scope.dart';
import 'package:iris/features/background_playback/resolver/fg_display_window.dart';
import 'package:iris/features/background_playback/resolver/segment_snap.dart';
import 'package:iris/features/background_playback/resolver/segment_span_math.dart';
import 'package:iris/features/background_playback/resolver/vm_tiled_plan.dart';
import 'package:iris/features/background_playback/services/background_alignment.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/services/background_sync_logic.dart';
import 'package:iris/features/background_playback/services/bg_resource_defaults.dart';
import 'package:iris/features/background_playback/services/bg_surface_layout.dart';
import 'package:iris/features/background_playback/services/current_foreground_media_key.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/meta_settings/data/value_codec.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/features/meta_settings/model/enum/setting_value_type.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;
import 'package:iris/store/kv/kv_keys.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/store/persistent_store.dart';
import 'package:iris/utils/app_instance.dart';
import 'package:iris/utils/logger.dart';
import 'package:iris/utils/path_conv.dart';

final _log = AreaKeyLog(LogKeys.legacyStore);

/// Writes the 副音 scenario's current occurrence.
///
/// Attached at startup to the 副音 playback provider, which becomes the single
/// scenario writer at runtime (ADR 0027). It stays null in store-free tests,
/// where the store keeps its own direct write.
typedef ScenarioPositionBookkeeper = Future<void> Function(
  PlaybackEntry entry, {
  required int index,
});

/// State holder of the 副音播放 subsystem.
///
/// The engine (BackgroundPlaybackScope) is a widget-layer observer: it watches
/// [BackgroundPlaybackState.enabled]/[currentIndex]/[queue] and opens files;
/// this store never talks to a player directly. Natural completion and user
/// navigation both funnel through [step]/[setPlaying] here so queue math has
/// exactly one home.
class BackgroundPlaybackStore extends PersistentStore<BackgroundPlaybackState> {
  BackgroundPlaybackStore() : super(const BackgroundPlaybackState());

  static const _key = KvKeys.backgroundPlaybackState;

  /// This window's remembered 副音 file (media key), kept in the session
  /// position payload. Null until the window plays something / a legacy load.
  String? _sessionFocusKey;

  /// Fields of [BackgroundPlaybackState] that describe WHERE this window is
  /// rather than app-wide preferences. They persist to the session-scoped
  /// position payload so two windows never inherit each other's queue.
  static const Set<String> _positionFields = {
    'queue',
    'queueWindowStart',
    'queueTotal',
    'shuffleSeed',
  };

  // ── Session lifecycle ──

  /// The ACTIVE background workspace's scenario id (the per-entry pairing
  /// decides which one), or null when it cannot be resolved (store-free tests).
  Future<String?> _bgScenarioId() async {
    // Never construct the scenario store before the DB is wired: its onReady
    // refresh would throw on an uninitialized repo (store-free tests, early
    // boot). 副音 position persistence is best-effort by design.
    if (!DbModule.isReady) return null;
    try {
      return (await ensureBackgroundPlaybackWorkspace()).id;
    } catch (_) {
      return null;
    }
  }

  /// Records the CURRENT 副音 item: this window's own cursor in the session
  /// position payload, plus (primary only) the shared scenario occurrence.
  ///
  /// 副音 keeps NO media progress (the engine's `saveProgress` is a no-op); it
  /// only remembers WHICH file of its list it was on, so a restart continues
  /// with that file.
  ///
  /// Multi-window: the position is per-window (the session payload), so the
  /// shared scenario row is written ONLY by the primary window — the first
  /// window's "last file" is the shared one; an extra window keeps its own and
  /// never overwrites it.
  Future<void> _persistCurrentOccurrence() async {
    try {
      final s = state;
      if (s.currentIndex < 0 || s.currentIndex >= s.queue.length) return;
      final file = s.queue[s.currentIndex];
      // SAF single-picked files carry no path: their identity is the document
      // uri, matching [backgroundMediaKey] / MediaNode.occurrencePath. Storing
      // the empty path would collapse every SAF file of one storage onto one
      // occurrence and the resume lookup could never find the right one.
      final occPath = file.path.isEmpty && file.uri.isNotEmpty
          ? canonicalOccurrencePath(file.uri)
          : canonicalOccurrencePath(file.path.join('/'));
      await _persistPosition(s,
          focusKey: canonicalKey(file.storageId, occPath));
      if (!AppInstance.isPrimary) return;
      final bookkeeper = _positionBookkeeper;
      if (bookkeeper != null) {
        // ADR 0027: the 副音 playback provider owns scenario-position writes;
        // this store only mirrors the window it already holds.
        await bookkeeper(
          PlaybackEntry(
            file: file,
            storageId: file.storageId,
            path: occPath,
            key: backgroundMediaKey(file),
            occurrenceIndex: 0,
            available: true,
          ),
          index: s.queueWindowStart + s.currentIndex,
        );
        return;
      }
      final scenarioId = await _bgScenarioId();
      if (scenarioId == null) return;
      await usePlaybackScenarioStore().setCurrentItemFor(
        scenarioId,
        occurrence: PlaybackOccurrenceId(
          storageId: file.storageId,
          path: occPath,
          occurrenceIndex: 0,
        ),
        // The ordering hint the bounded page read anchors on: the global
        // position in the current view, never a page-local row.
        virtualPos: s.queueWindowStart + s.currentIndex,
      );
    } catch (_) {
      // Best-effort: a store-free context (no scenario DB) simply has nowhere
      // to record the position; playback is unaffected.
    }
  }

  /// The scenario-position writer attached at startup (see
  /// [ScenarioPositionBookkeeper]), or null in store-free tests.
  ScenarioPositionBookkeeper? _positionBookkeeper;

  /// Hands the scenario-position write to [bookkeeper] (the 副音 playback
  /// provider). Null restores the store's own write.
  void attachPositionBookkeeper(ScenarioPositionBookkeeper? bookkeeper) {
    _positionBookkeeper = bookkeeper;
  }

  /// Test seam for the delegation above.
  @visibleForTesting
  Future<void> debugPersistCurrentOccurrence() => _persistCurrentOccurrence();

  /// Writes THIS window's 副音 cursor to the session-scoped position key.
  ///
  /// [focusKey] is the remembered media key (see [_persistedOccurrenceKey]).
  /// Best-effort: the position is a convenience, never a prerequisite for
  /// playback.
  Future<void> _persistPosition(
    BackgroundPlaybackState s, {
    String? focusKey,
  }) async {
    if (focusKey != null) _sessionFocusKey = focusKey;
    try {
      final json = s.toJson();
      await getSessionKvStore().write(
        key: KvKeys.backgroundPlaybackPosition,
        value: jsonEncode({
          for (final field in _positionFields) field: json[field],
          'focusKey': _sessionFocusKey,
        }),
      );
    } catch (e) {
      _log.w('Error saving 副音 position: $e');
    }
  }

  /// Overlays THIS window's queue/cursor over the shared preferences blob.
  ///
  /// A legacy install has the queue inside the shared blob and no position key
  /// yet: that value seeds the window that loads first (nothing is lost on
  /// upgrade), and from then on each window keeps its own.
  Future<BackgroundPlaybackState> _mergeSessionPosition(
    BackgroundPlaybackState base,
  ) async {
    try {
      final raw = await getSessionKvStore()
          .read(key: KvKeys.backgroundPlaybackPosition);
      if (raw == null) return base;
      final map = json.decode(raw) as Map<String, dynamic>;
      _sessionFocusKey = map['focusKey'] as String?;
      final queueRaw = map['queue'];
      final queue = queueRaw is List
          ? [
              for (final e in queueRaw)
                if (e is Map<String, dynamic>) FileItem.fromJson(e),
            ]
          : base.queue;
      return base.copyWith(
        queue: queue,
        queueWindowStart:
            (map['queueWindowStart'] as num?)?.toInt() ?? base.queueWindowStart,
        queueTotal: (map['queueTotal'] as num?)?.toInt() ?? base.queueTotal,
        shuffleSeed:
            (map['shuffleSeed'] as num?)?.toInt() ?? base.shuffleSeed,
      );
    } catch (e) {
      _log.w('副音 position read failed: $e');
      return base;
    }
  }

  /// The persisted 副音 position for the active background workspace, as a
  /// canonical media key, or null when nothing is remembered (first run).
  ///
  /// This window's own remembered key wins; the shared scenario row is only a
  /// seed (legacy installs and the very first 副音 start in a new window).
  ///
  /// Mirrors [backgroundMediaKey]: a SAF single-picked file has an EMPTY segment
  /// path, so its identity is the persisted `uri`. A path-only key here would
  /// never match the live file's [backgroundMediaKey] and the resume lookup
  /// (`indexWhere`) would miss on every restart.
  Future<String?> _persistedOccurrenceKey() async {
    if (_sessionFocusKey != null) return _sessionFocusKey;
    try {
      final scenarioId = await _bgScenarioId();
      if (scenarioId == null) return null;
      final state = await usePlaybackScenarioStore().getState(scenarioId);
      final occurrence = state?.currentPlaybackOccurrence;
      if (occurrence == null) return null;
      // The stored path is already the canonical occurrence form
      // ([_persistCurrentOccurrence]), which `canonicalKey` normalizes exactly
      // like `backgroundMediaKey` — including the SAF uri-as-path case.
      return canonicalKey(occurrence.storageId, occurrence.path);
    } catch (_) {
      return null;
    }
  }

  /// Mirrors the background scenario's repeat and shuffle into the bg store's
  /// in-memory fields.
  ///
  /// `repeat`/`order`/seed are SCENARIO-mechanism concerns (per entry), so the
  /// scenario is authoritative; this store only caches them for synchronous
  /// reads by the shuffle button and the queue-sync comparison.
  ///
  /// One-time upgrade (ADR 0033): the shuffle used to live only in this
  /// store's KV, so a scenario that is still sequential with no seed adopts
  /// the cached value (shuffle defaults ON) - an enabled shuffle is never
  /// silently disabled by the move.
  ///
  /// The adoption is guarded by a persisted MARKER, not by "the scenario still
  /// has its seed": the shared queue menu writes the scenario's order through
  /// `toggleShuffleFor`, which clears the seed without touching this store, so
  /// the old inference re-enabled a shuffle the user had just turned OFF. The
  /// marker is written by the adoption itself and by every explicit shuffle
  /// choice, so it can only ever run once. Best-effort.
  Future<void> _syncPrefsFromScenario(String scenarioId,
      {bool adoptLegacyShuffle = true}) async {
    try {
      final scenarioStore = usePlaybackScenarioStore();
      final scenario = await scenarioStore.getScenario(scenarioId);
      if (scenario == null) return;
      final scenarioState = await scenarioStore.getState(scenarioId);
      var order = scenario.order;
      var seed = scenarioState?.shuffleSeed;
      if (!adoptLegacyShuffle) {
        // A write made on the shared queue surface is the user's explicit
        // choice: retire the one-time adoption for good, or its inference
        // (sequential + no seed + a cached mirror ON) immediately undoes it.
        try {
          await _writeAux(kBgShuffleAdoptedMarker, 'true');
        } catch (_) {}
      }
      final adopted =
          adoptLegacyShuffle && await _shuffleAdoptionDone();
      if (adoptLegacyShuffle &&
          !adopted &&
          order == PlaybackOrder.sequential &&
          seed == null &&
          state.shuffle) {
        seed = state.shuffleSeed == 0
            ? (DateTime.now().millisecondsSinceEpoch & 0x7fffffff)
            : state.shuffleSeed;
        order = PlaybackOrder.shuffled;
        set(state.copyWith(shuffle: true, shuffleSeed: seed));
        await scenarioStore.setOrderFor(scenarioId, order, shuffleSeed: seed);
        await _writeAux(kBgShuffleAdoptedMarker, 'true');
      }
      final shuffled = order == PlaybackOrder.shuffled && seed != null;
      if (state.bgRepeat == scenario.repeatMode &&
          state.shuffle == shuffled &&
          state.shuffleSeed == (seed ?? 0)) {
        return;
      }
      set(state.copyWith(
        bgRepeat: scenario.repeatMode,
        shuffle: shuffled,
        shuffleSeed: seed ?? 0,
      ));
    } catch (_) {}
  }

  /// Whether the one-time shuffle adoption has already run (or was retired by
  /// an explicit choice). Read lazily so the marker never blocks startup.
  Future<bool> _shuffleAdoptionDone() async {
    if (!MetaSettingsModule.ready) return false;
    try {
      final rows = await MetaSettingsModule.loadBgRows();
      return rows[kBgShuffleAdoptedMarker] != null;
    } catch (_) {
      return false;
    }
  }

  /// Refreshes the cached repeat/shuffle from [scenarioId]'s workspace row.
  ///
  /// The shared queue surface writes order/seed straight to the scenario, so
  /// the mirror must be re-read whenever that surface changes the order.
  Future<void> syncSurfacePrefs(String scenarioId) =>
      _syncPrefsFromScenario(scenarioId);

  /// Starts background playback from a concrete candidate list (never empty).
  /// Default shuffle applies here so the very first 副音 play is random.
  ///
  /// [applyScope] records the 作用范围 of this run (defaults to the persisted
  /// preference); [anchorKey] is the media a non-`all` run applies to.
  ///
  /// [focusControl] hands the shared controls to the new engine immediately.
  /// It follows [BackgroundPlaybackState.autoFocusControl], so the meta switch
  /// is the single authority over whether starting 副音 steals the controls.
  ///
  /// [autoplay] seeds [BackgroundPlaybackState.bgAutoPlay]; auto-start callers
  /// pass the foreground's live transport so a paused foreground is never
  /// force-resumed by a 副音 activation.
  Future<void> enableWithQueue(
    List<FileItem> files, {
    BgQueueWindow? window,
    BgApplyScope? applyScope,
    String? anchorKey,
    bool? focusControl,
    bool autoplay = true,
  }) async {
    if (files.isEmpty) {
      _log.w('enableWithQueue: empty candidate list refused');
      return;
    }
    // repeat/shuffle are the background SCENARIO's (per entry): mirror them in
    // before the queue is built.
    final prefsScenarioId = await _bgScenarioId();
    if (prefsScenarioId != null) {
      await _syncPrefsFromScenario(prefsScenarioId);
    }
    // The queue is a WINDOW over the scenario stream, already in the scenario's
    // order (its shuffle included), so it is never re-shuffled here. A
    // caller-supplied list is treated as a window at the head.
    final w = window ?? BgQueueWindow.ofList(List<FileItem>.of(files));
    final ordered = w.files;
    if (ordered.isEmpty) {
      _log.w('enableWithQueue: empty window refused');
      return;
    }
    // The queue keeps the foreground's own file (it is the 音库 source for the
    // NEXT foreground); the same-file guard only decides where playback STARTS.
    // Resume the REMEMBERED file (per entry) — the pool's window carries its
    // key, a caller-supplied list falls back to the scenario occurrence — and
    // run it through the SAME guard as every other landing: a remembered file
    // that is the foreground right now would be the same media on two engines.
    final remembered = w.focusKey ?? await _persistedOccurrenceKey();
    final startIndex = BackgroundQueueLogic.pickStartIndex(
      queue: ordered,
      preferredKeys: [if (remembered != null) remembered],
      excludedKey: excludedForegroundKey(),
    );
    final bool focus = focusControl ?? state.autoFocusControl;
    final scope = applyScope ?? state.applyScope;
    set(state.copyWith(
      enabled: true,
      gateOpen: true,
      bgOutOfScope: false,
      bgQueueEnded: false,
      controlTarget:
          focus ? ControlTarget.background : ControlTarget.foreground,
      displayTarget: ControlTarget.foreground,
      applyScope: scope,
      scopeAnchorKey:
          scope == BgApplyScope.all ? null : (anchorKey ?? currentScopeKey()),
      bgOffMediaKeys: const <String>{},
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      queue: ordered,
      queueWindowStart: w.start,
      queueTotal: w.total,
      currentIndex: startIndex,
      bgAutoPlay: autoplay,
      // A fresh enable re-arms the duration probe: the two verdict sets are what
      // gate which entries the probe observer will even try, and its fingerprint
      // is keyed on this seq — without the reset a member that failed on the LAST
      // run (file temporarily unreadable, storage offline) stayed excluded
      // forever, red, until an app restart or an explicit per-row retry.
      bgDurationFailedKeys: const <String>{},
      bgDurationUnknownKeys: const <String>{},
      bgDurationProbeSeq: state.bgDurationProbeSeq + 1,
      // The anchoring mode is decided by the automatic rule inside the runtime
      // observer (it needs the live foreground DURATION, which may not be parsed
      // yet at enable time). Reset the display field to the neutral mode so a
      // previous run's answer (e.g. 尾部锚定) cannot linger until then.
      alignMode: BgAlignMode.sameClock,
      // A fresh run must never inherit the previous run's authoritative offset:
      // every other run start ([disable] / [stopGate] / [openGate] /
      // [restartForCurrent]) clears it, and a stale offset combined with a fresh
      // queue whose 副音 still sits at its head is what dragged the video back
      // to 00:00 through the continuous drift correction.
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      bgExhausted: false,
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
    ));
    await save(state);
    await _persistCurrentOccurrence();
  }

  /// Full stop (the quick bar's power switch / the float panel's X): the engine
  /// is stopped by the scope, the control target returns to the foreground
  /// player and the queue position is cleared so a later enable starts clean.
  Future<void> disable() async {
    set(state.copyWith(
      enabled: false,
      gateOpen: false,
      bgOutOfScope: false,
      bgQueueEnded: false,
      controlTarget: ControlTarget.foreground,
      displayTarget: ControlTarget.foreground,
      bgAutoPlay: false,
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      bgExhausted: false,
      currentIndex: -1,
      scopeAnchorKey: null,
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      openQuickPanel: BgQuickPanel.none,
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
      segmentEditMode: false,
      segmentEditDraft: null,
      segmentEditStageOnly: false,
    ));
    await save(state);
  }

  // ── Gate / feature (开机状态) ──

  /// Arms the run WITHOUT playing anything: the engine is built, but no file is
  /// loaded, [BackgroundPlaybackState.bgAutoPlay] stays false and the gate stays
  /// CLOSED. This is the "feature on, stopped" state of a fresh launch
  /// ([BackgroundPlaybackState.startArmed]) and of the 副音 menu's ON row. No
  /// scope/映射 auto-start may fire until the user opens the gate from the quick
  /// bar ("用户按快速栏播放后才允许自动").
  void armRunStopped() {
    if (state.enabled) return;
    set(state.copyWith(
      enabled: true,
      gateOpen: false,
      bgOutOfScope: false,
      bgQueueEnded: false,
      bgAutoPlay: false,
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      currentIndex: -1,
      controlTarget: ControlTarget.foreground,
      displayTarget: ControlTarget.foreground,
      bgExhausted: false,
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
    ));
  }

  /// Explicit gate stop (quick-bar gate OFF / the bg stop button): stop playing
  /// and latch the gate closed so NO scope auto-resumes or auto-starts 副音
  /// until the user opens the gate again. The run (enabled, queue, index,
  /// anchor) and the warm engine always survive — this is never a [disable].
  ///
  /// A deactivation leaves the pair fully independent WITHOUT rewriting the
  /// linkage preferences ([BackgroundPlaybackState.seekLink]/
  /// [BackgroundPlaybackState.lockLevel] keep their values, so the next
  /// activation resumes the saved behavior): the shared controls and the
  /// picture are handed back to the FOREGROUND, and every fg↔bg mirror already
  /// stands down on the closed gate — so at runtime the two run in sync with
  /// nothing, exactly like 完全独立.
  ///
  /// The mapped/silence override is dropped here too ("统一退出"): a gate stop
  /// must always leave 副音 unable to sound, regardless of the E 节 state it
  /// interrupted. How much media state is released is the runtime's choice,
  /// driven by [BackgroundPlaybackState.gateStopBehavior] (pause vs unload).
  void stopGate() {
    if (!state.enabled) return;
    set(state.copyWith(
      gateOpen: false,
      bgOutOfScope: false,
      bgQueueEnded: false,
      bgAutoPlay: false,
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      controlTarget: ControlTarget.foreground,
      displayTarget: ControlTarget.foreground,
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
    ));
  }

  /// Gate open for the current foreground: permits playback, clears [mediaKey]'s
  /// opt-out, re-anchors a [BgApplyScope.currentOnly] run and re-aligns.
  /// [stepForward] walks the queue one step (wrap) first — the「仅当前」
  /// [BgReactivateMode.nextBg] behavior; false keeps the loaded file
  /// ([BgReactivateMode.sameBg]). Session-only, no write.
  ///
  /// Activation follows [BackgroundPlaybackState.autoFocusControl] (the 开启
  /// 副音时先切换控制权 preference): with it on, the shared controls move to
  /// 副音, mirroring the first [enableWithQueue]. The picture is never stolen
  /// — the display target stays wherever it was.
  ///
  /// [autoplay] is the transport the activation lands on: the gate is a
  /// PERMISSION, not a play command, so a caller that activates while the
  /// foreground is paused passes `false` — the run loads paused and the pair's
  /// transport is left untouched (the fg is never force-resumed).
  ///
  /// A [stepForward] that finds NO eligible next entry (`Repeat.none` at the
  /// pool's end, or a queue whose every candidate is the foreground file) must
  /// NOT restart the loaded track: it keeps the file, stays PAUSED and does not
  /// bump [BackgroundPlaybackState.bgRunSeq] — the same verdict [step] reaches.
  /// Bumping the run with a stale index is what made 「下一首」 at the end REPLAY
  /// the last track.
  Future<void> openGate({
    String? mediaKey,
    bool stepForward = false,
    bool autoplay = true,
  }) async {
    if (!state.enabled) return;
    int nextIndex = state.currentIndex;
    BgQueueWindow? slid;
    // True when a [stepForward] re-activation ran out of eligible entries.
    bool advanceBlocked = false;
    // True when the block came from the LIST being over (Repeat.none walked off
    // the end) rather than from the double-play guard rejecting every candidate.
    bool listOver = false;
    // The pair is ALREADY handed back (`bgQueueEnded`): there is nothing on the
    // air, so this open is a re-activation of a stopped run rather than an
    // advance of a live one. A blocked 下一首 then means "nowhere to go",
    // not "keep what you were hearing".
    final bool wasHandedBack = state.bgQueueEnded;
    if (state.queue.isEmpty) {
      nextIndex = -1;
    } else if (state.currentIndex < 0) {
      // A queue that never started (a fresh enable, or one whose only member
      // is the foreground file) still has to land somewhere playable — the
      // queue itself is the complete pool, so the head is NOT automatically
      // safe to open.
      nextIndex = BackgroundQueueLogic.pickStartIndex(
        queue: state.queue,
        excludedKey: excludedForegroundKey(),
      );
    } else if (stepForward) {
      // 下一首 re-activation walks the queue through the SAME step math as a
      // manual step, so the foreground double-play guard ([excludedForegroundKey])
      // applies here too. Repeat.one normalizes to all (a user re-activation
      // always advances); Repeat.none is HONOURED — running off the end of the
      // pool must stop rather than wrap to the head; a fully-excluded queue
      // keeps the loaded track.
      advanceBlocked = true;
      final excluded = excludedForegroundKey();
      final Repeat repeat =
          state.bgRepeat == Repeat.one ? Repeat.all : state.bgRepeat;
      // In-window fast path: no await is taken, so a plain re-activation lands
      // synchronously (callers assert the state right after the call).
      final candidates = _stepCandidates(forward: true, repeat: repeat);
      // Same discriminator as [step]: an empty candidate list is the list's end,
      // while entries the guard rejects below are a double-play collision (the
      // queue still has tracks, so it must keep the pair).
      listOver = candidates.isEmpty;
      final int n = state.queue.length;
      final int start = state.queueWindowStart;
      int? fastOffset;
      var needsSlide = false;
      for (final g in candidates) {
        if (g < start || g >= start + n) {
          needsSlide = true;
          break;
        }
        final file = state.queue[g - start];
        if (excluded != null && backgroundMediaKey(file) == excluded) continue;
        fastOffset = g - start;
        break;
      }
      if (fastOffset != null) {
        nextIndex = fastOffset;
        advanceBlocked = false;
      } else if (needsSlide) {
        // A slide resolves the game window through the DB. It MUST join the
        // same chain as [step]/[jumpToOccurrence]: two presses (or a
        // re-activation overlapping one) that both resolve before either
        // writes computed the same target and advanced only once.
        final landed = await _serializedMove(() async {
          // Re-read from the state the previous move left behind.
          final excludedNow = excludedForegroundKey();
          final repeatNow =
              state.bgRepeat == Repeat.one ? Repeat.all : state.bgRepeat;
          for (final g
              in _stepCandidates(forward: true, repeat: repeatNow)) {
            final resolved = await _resolveGlobalIndex(g);
            if (resolved == null) continue;
            if (excludedNow != null &&
                backgroundMediaKey(resolved.file) == excludedNow) {
              continue;
            }
            return resolved;
          }
          return null;
        });
        if (landed != null) {
          nextIndex = landed.offset;
          slid = landed.window;
          advanceBlocked = false;
        }
      }
      // A 下一首 press on a pair that has ALREADY run off the end of its queue is
      // not an advance — there is nothing playing to advance. The quick bar draws
      // its "play" glyph from `bgPairInEffect` (false here), so the press means
      // 「在这片开启副音」 and must sound something: the loaded track is the last
      // one it played, so re-opening THAT is the honest answer. Without this the
      // press wrote `bgQueueEnded` straight back and stayed paused, and under
      // 仅当前 + 「下一首」 (both defaults in a `Repeat.none` run) the gate did
      // nothing no matter how often it was pressed.
      //
      // Deliberately limited to the handed-back state: a LIVE advance that finds
      // nowhere to go still keeps the track PAUSED and must not replay it (the
      // `bgQueueEnded` latch stays), which is the documented verdict of [step].
      if (advanceBlocked && listOver && wasHandedBack) {
        advanceBlocked = false;
      }
    }
    final bool hasKey = mediaKey != null && mediaKey.isNotEmpty;
    set(state.copyWith(
      gateOpen: true,
      bgOutOfScope: false,
      // A 「下一首」 re-activation that ran out of eligible entries leaves
      // nothing to sound: hand the controls back just like [step] does. Only a
      // real list end qualifies — a collision still has tracks to play.
      bgQueueEnded: advanceBlocked && listOver,
      // An advance that found nothing keeps the loaded track and stays PAUSED
      // (mirrors [step]'s verdict) instead of replaying it.
      bgAutoPlay: advanceBlocked ? false : autoplay,
      controlTarget: state.autoFocusControl
          ? ControlTarget.background
          : state.controlTarget,
      queue: slid?.files ?? state.queue,
      queueWindowStart: slid?.start ?? state.queueWindowStart,
      queueTotal: slid?.total ?? state.queueTotal,
      currentIndex: nextIndex,
      bgOffMediaKeys:
          hasKey ? (Set<String>.of(state.bgOffMediaKeys)..remove(mediaKey)) : state.bgOffMediaKeys,
      scopeAnchorKey:
          hasKey && state.applyScope == BgApplyScope.currentOnly
              ? mediaKey
              : state.scopeAnchorKey,
      // No run restart when nothing moved: bumping the run with the stale index
      // is what re-opened (replayed) the last track.
      bgRunSeq: advanceBlocked ? state.bgRunSeq : state.bgRunSeq + 1,
      bgExhausted: false,
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
    ));
    // A 下一首 re-activation moved the file: remember it so a restart resumes
    // there (the run position lives on the background scenario). A blocked one
    // did not move, so there is nothing new to remember.
    if (!advanceBlocked) await _persistCurrentOccurrence();
  }

  // ── A-中心-B 段编辑器 (session-only) ──

  /// Enters A-B editing: publishes [draft], pauses 副音 and hands the shared
  /// controls back to the FOREGROUND (the editor draws the fg axis). The
  /// foreground pause is issued by the entry point (the store has no foreground
  /// player); every freeze guard reads [segmentEditMode].
  ///
  /// The editor's background selection IS the live queue: prev/next and the
  /// queue panel both operate on [BackgroundPlaybackState.queue], so the file
  /// under edit is always the file being heard. There is no separate session
  /// candidate pool.
  void enterSegmentEdit(
    SegmentEditDraft draft, {
    bool stageOnly = false,
  }) {
    if (!state.enabled) return;
    set(state.copyWith(
      segmentEditMode: true,
      segmentEditDraft: draft,
      segmentEditStageOnly: stageOnly,
      bgAutoPlay: false,
      controlTarget: ControlTarget.foreground,
    ));
  }

  /// Replaces the in-progress span while editing (drag ticks). No-op when the
  /// editor is closed.
  void updateSegmentEditDraft(SegmentEditDraft draft) {
    if (!state.segmentEditMode) return;
    set(state.copyWith(segmentEditDraft: draft));
  }

  /// Leaves A-B editing and restores transport. Never persists a draft —
  /// saving is the editor's explicit command.
  void exitSegmentEdit() {
    if (!state.segmentEditMode && state.segmentEditDraft == null) return;
    set(state.copyWith(
      segmentEditMode: false,
      segmentEditDraft: null,
      segmentEditStageOnly: false,
    ));
  }

  // ── Engine-facing session controls ──

  void setPlaying(bool playing) {
    if (!state.enabled || !state.gateOpen) return;
    // A real play ends any step/frame-induced transport hold: from here on the
    // mirror may follow the pair again.
    if (playing) BgTransportHold.instance.clear();
    // Only a REAL transport change clears the 虚拟剪播 suspension. A redundant
    // `setPlaying(false)` arrives from mirrors that still re-assert the paused
    // state, and clearing the flag there would silently lose the auto-resume
    // when the foreground leaves the cut.
    final bool changed = playing != state.bgAutoPlay;
    set(state.copyWith(
      bgAutoPlay: playing,
      // A real play resumes the run: it is no longer "ended".
      bgQueueEnded: playing ? false : state.bgQueueEnded,
      bgSuspendedByFakeCut: changed ? false : state.bgSuspendedByFakeCut,
    ));
  }

  /// Walks the queue by GLOBAL scenario index, sliding the window when the
  /// target falls outside it. [excludedKey] is the foreground current file's
  /// key — the double-play guard. Returns false when no eligible next item
  /// exists (caller pauses instead of looping onto the foreground file).
  ///
  /// [userInitiated] marks a MANUAL switch (queue panel, control bar,
  /// keyboard via the router): it raises the one-shot [userBgSwitchSeq]
  /// signal so the VM link can ask how the current segment should remember
  /// it. System moves (tiling, scope, mapping, completion) leave it false.
  Future<bool> step({
    required bool forward,
    String? excludedKey,
    bool userInitiated = false,
  }) async {
    if (!state.enabled) return false;
    // A-B editor open: transport is frozen — prev/next is a hard no-op. The
    // editor exists only to align and save/discard the current pair, so it must
    // never swap the file out from under the span being adjusted.
    if (state.segmentEditMode) return false;
    // A mapped playMedia segment owns the audible output, but a user step
    // stays legal: abandon the override with the abort latch (the scope sees
    // it and skips its own exit step) and advance the natural queue exactly
    // once below. The foreground is never touched; the new file goes through
    // the normal alignment chain (pause + ask when it needs aligning).
    if (state.mappedFile != null) _abandonMappedForUserStep();
    // A queue move is not a transport decision: keep the mirror from copying
    // the open-induced pause onto the video. Cleared by the next real play or
    // explicit user transport.
    BgTransportHold.instance.raise();
    // User navigation treats Repeat.one like Repeat.all (wrap) — replaying is
    // a natural-completion behavior only.
    final effectiveRepeat =
        state.bgRepeat == Repeat.one ? Repeat.all : state.bgRepeat;
    // The queue is a WINDOW: resolve each candidate by its GLOBAL scenario
    // index, sliding the window when it falls outside. The guard excludes a
    // single file, so at most two candidates can matter. SERIALIZED: the
    // candidate list is read from the state the PREVIOUS move left behind, so
    // two presses that arrive before a slide resolve lands still advance two
    // tracks instead of both resolving the same target (see [_serializedMove]).
    return _serializedMove(() async {
      final List<int> candidates =
          _stepCandidates(forward: forward, repeat: effectiveRepeat);
      // Empty candidates = `Repeat.none` walked off the list. A non-empty list
      // whose entries were all rejected below is a double-play COLLISION, which
      // must keep the pair (the queue still has tracks).
      final bool listOver = candidates.isEmpty;
      for (final g in candidates) {
        final landed = await _resolveGlobalIndex(g);
        if (landed == null) continue;
        if (excludedKey != null &&
            backgroundMediaKey(landed.file) == excludedKey) {
          continue;
        }
        // A discrete step always bumps the event seq (even a single-item wrap
        // that keeps the same index): the runtime observer uses it to keep the
        // step out of the position mirror under BgStepMode.swapOnly.
        set(state.copyWith(
          queue: landed.window.files,
          queueWindowStart: landed.window.start,
          queueTotal: landed.window.total,
          currentIndex: landed.offset,
          bgQueueEnded: false,
          bgStepSeq: state.bgStepSeq + 1,
          bgUserAlignSeq:
              userInitiated ? state.bgUserAlignSeq + 1 : state.bgUserAlignSeq,
          userBgSwitchSeq:
              userInitiated ? state.userBgSwitchSeq + 1 : state.userBgSwitchSeq,
          userBgSwitchIndex:
              userInitiated ? landed.offset : state.userBgSwitchIndex,
        ));
        await _persistCurrentOccurrence();
        return true;
      }
      // End of queue (repeat none) or every candidate collides with the
      // foreground file — stop advancing but keep the current media loaded.
      //
      // Only an ACTUAL list end means "nothing left to sound": then the
      // controls/picture go back to the video (the run is not dead — a step back
      // or a row tap lands straight back on 副音). A double-play collision still
      // HAS a queue, so it must not hand the pair back; `_stepCandidates` is the
      // discriminator — it is empty exactly when `Repeat.none` walked off the
      // list (every other mode wraps, and a collision still yields a candidate
      // that the loop merely rejected).
      set(state.copyWith(
        bgAutoPlay: false,
        bgQueueEnded: listOver,
      ));
      return false;
    });
  }

  /// Global scenario indices a step visits, in order. The double-play guard
  /// excludes at most one file, so two candidates are always enough; the cap
  /// also bounds the wrap search over a huge stream.
  List<int> _stepCandidates({
    required bool forward,
    required Repeat repeat,
  }) {
    final n = state.queue.length;
    if (n == 0) return const [];
    final total = state.queueTotal > 0 ? state.queueTotal : n;
    final current = state.queueWindowStart + state.currentIndex;
    if (repeat == Repeat.none) {
      // A non-looping walk stops at the list's ends, but a COLLISION is not an
      // end (GATE-5): the immediate neighbour being the foreground file must
      // not make 下一首 dead when the entry after it is playable. Two
      // candidates, like the wrap modes (the guard rejects at most one).
      final out = <int>[];
      for (var i = 1; i <= 2; i++) {
        final g = current + (forward ? i : -i);
        if (g < 0 || g >= total) break;
        out.add(g);
      }
      return out;
    }
    final out = <int>[];
    var g = current;
    for (var i = 0; i < total && out.length < 2; i++) {
      g += forward ? 1 : -1;
      g = ((g % total) + total) % total;
      out.add(g);
    }
    return out;
  }

  /// Resolves a GLOBAL scenario index to the file that holds it plus the window
  /// it belongs to — reusing the window the runtime already holds when the
  /// index is inside it, otherwise resolving (and thus sliding to) the
  /// containing page.
  Future<({BgQueueWindow window, int offset, FileItem file})?>
      _resolveGlobalIndex(int g) async {
    final n = state.queue.length;
    final start = state.queueWindowStart;
    if (g >= start && g < start + n) {
      return (
        window: BgQueueWindow(
          files: state.queue,
          start: start,
          total: state.queueTotal,
        ),
        offset: g - start,
        file: state.queue[g - start],
      );
    }
    final w = await _resolveWindowContaining(g);
    if (w == null) return null;
    final off = g - w.start;
    if (off < 0 || off >= w.files.length) return null;
    return (window: w, offset: off, file: w.files[off]);
  }

  /// Resolves the scenario page containing global index [g]; null when the
  /// background workspace cannot be resolved (store-free tests).
  Future<BgQueueWindow?> _resolveWindowContaining(int g) async {
    if (g < 0 || !DbModule.isReady) return null;
    try {
      return await BackgroundScenarioPool.shared.windowAt(g);
    } catch (_) {
      return null;
    }
  }

  /// Tail of the chain that runs queue MOVES one at a time, plus the count of
  /// moves that are in flight (0 = the chain is idle).
  Future<void> _moveTail = Future<void>.value();
  int _movePending = 0;

  /// Runs [body] after every earlier move has finished. Errors are handed to
  /// the caller but never wedge the chain: one failed move must not freeze
  /// every later one.
  ///
  /// When the chain is IDLE, [body] runs immediately (synchronously up to its
  /// first await): callers like `openGate`/`jumpTo` must land their state in the
  /// same turn they were called, or an un-awaited caller reads the old value.
  /// Only a move that arrives while another is in flight is deferred behind it.
  Future<T> _serializedMove<T>(Future<T> Function() body) {
    if (_movePending == 0) {
      _movePending++;
      final Future<T> result = body();
      _moveTail = result.then<void>((_) {}, onError: (Object _) {});
      return result.whenComplete(() => _movePending--);
    }
    _movePending++;
    final Future<T> result = _moveTail.then((_) => body());
    _moveTail = result.then<void>((_) {}, onError: (Object _) {});
    return result.whenComplete(() => _movePending--);
  }

  // Natural completion is owned by the engine host
  // (`BackgroundPlaybackScope.onCompleted` → queue-end / repeat-one / the
  // runtime observer's continuation). A second decision table lived here once
  // and had no production caller; keeping it invited two opposite answers (see
  // R7 in `docs/features/background-playback/recurrences.md`).

  // ── Prefs ──

  Future<void> cycleTarget() async {
    if (!state.enabled || !state.gateOpen) return;
    // Session-only routing: `controlTarget` is excluded from JSON, so a save
    // here would serialize the whole queue to KV without changing one byte.
    set(state.copyWith(
      controlTarget: state.controlTarget == ControlTarget.background
          ? ControlTarget.foreground
          : ControlTarget.background,
    ));
  }

  Future<void> setShowBgVideo(bool value) async {
    set(state.copyWith(showBgVideo: value));
    await save(state);
  }

  /// The one picture-routing action every surface calls.
  ///
  /// fullscreen: arm [showBgVideo] and flip which picture is shown (the display
  /// target). pip/split: toggle the floating 副音 pane - the foreground picture
  /// never leaves, so the display target would be a dead action there.
  Future<void> toggleBgPicture() async {
    if (!state.enabled || !state.gateOpen) return;
    if (state.bgVideoLayout == BgVideoLayout.fullscreen) {
      await setShowBgVideo(true);
      await cycleDisplayTarget();
    } else {
      await setShowBgVideo(!state.showBgVideo);
    }
  }

  /// Persists the 副音 video-surface layout choice.
  Future<void> setBgVideoLayout(BgVideoLayout value) async {
    set(state.copyWith(bgVideoLayout: value));
    await save(state);
  }

  /// Pip anchor cell (see [BgPipAnchor]).
  Future<void> setBgPipAnchor(BgPipAnchor value) async {
    set(state.copyWith(bgPipAnchor: value));
    await save(state);
  }

  /// Pip window size, clamped to the supported range.
  Future<void> setBgPipSizePercent(int value) async {
    set(state.copyWith(
      bgPipSizePercent:
          value.clamp(kMinBgPipSizePercent, kMaxBgPipSizePercent),
    ));
    await save(state);
  }

  /// Split orientation (see [BgSplitAxis]).
  Future<void> setBgSplitAxis(BgSplitAxis value) async {
    set(state.copyWith(bgSplitAxis: value));
    await save(state);
  }

  /// Split primary-pane share, clamped to the supported range.
  Future<void> setBgSplitPrimaryPercent(int value) async {
    set(state.copyWith(
      bgSplitPrimaryPercent:
          value.clamp(kMinBgSplitPrimaryPercent, kMaxBgSplitPrimaryPercent),
    ));
    await save(state);
  }

  /// Collapse/expand of the float panel (pill). Never stops 副音 playback —
  /// closing the subsystem is the X button / [disable] only.
  Future<void> setPanelVisible(bool value) async {
    if (!state.enabled) return;
    set(state.copyWith(bgPanelVisible: value));
  }

  /// Foreground media switch → re-resolve mapping of the new foreground file.
  /// The resolver (P5) reads this; the row is here so the pref persists with
  /// the subsystem's own state.
  Future<void> setFollowFgSwitch(bool value) async {
    set(state.copyWith(bgFollowsFgSwitch: value));
    await save(state);
  }

  /// Natural-playback rate lock (bg follows the foreground app rate).
  Future<void> setRateLock(bool value) async {
    set(state.copyWith(bgRateLock: value));
    await save(state);
  }

  /// Same-file double-play guard override (default OFF = still guarded).
  Future<void> setAllowSameFgBgFile(bool value) async {
    set(state.copyWith(allowSameFgBgFile: value));
    await save(state);
  }

  // ── Startup preload (sub_media §1) ──

  /// Toggles the always-present secondary engine (default OFF).
  Future<void> setKeepWarmPlayer(bool value) async {
    set(state.copyWith(keepWarmPlayer: value));
    await _writeAux(
      _kAuxKeepWarm,
      ValueCodec.encode(SettingValueType.bool, value),
    );
    // The marker retires the one-time reset for BOTH flags, so the other
    // flag's pre-reset row must be rewritten with its effective value: while
    // the marker was absent the reset IGNORED that row, and leaving it would
    // resurrect it on the next launch.
    await _writeAux(
      _kAuxStartArmed,
      ValueCodec.encode(SettingValueType.bool, state.startArmed),
    );
    // A deliberate choice opts out of the one-time resource reset for good.
    await _writeAux(kBgResourceDefaultsMarker, 'true');
  }

  /// 开机状态: whether the 副音 feature is armed (on, stopped) at launch.
  /// Independent of [setKeepWarmPlayer]. A runtime change only takes effect on
  /// the NEXT launch — it never arms or disarms the current session.
  Future<void> setStartArmed(bool value) async {
    set(state.copyWith(startArmed: value));
    await _writeAux(
      _kAuxStartArmed,
      ValueCodec.encode(SettingValueType.bool, value),
    );
    // Same as [setKeepWarmPlayer]: the shared marker makes the untouched
    // flag's old row authoritative again, so persist its effective value.
    await _writeAux(
      _kAuxKeepWarm,
      ValueCodec.encode(SettingValueType.bool, state.keepWarmPlayer),
    );
    await _writeAux(kBgResourceDefaultsMarker, 'true');
  }

  /// Drops the resident secondary engine (the 副音-menu "彻底关闭后台").
  ///
  /// The engine normally stays resident for the session (rebuilding it is the
  /// black flash), so a release needs an explicit signal: the runtime keys its
  /// residency latch on [BackgroundPlaybackState.engineReleaseSeq] and builds
  /// a fresh engine on the next enable. Callers first turn the run and the
  /// warm preference off; this only publishes the release.
  Future<void> releaseEngine() async {
    set(state.copyWith(engineReleaseSeq: state.engineReleaseSeq + 1));
  }

  /// What the quick-bar gate / bg stop button does on close (pause vs unload).
  /// Applies to the NEXT gate stop; the persisted row lives in `bg.` AUX.
  Future<void> setGateStopBehavior(BgGateStopBehavior value) async {
    set(state.copyWith(gateStopBehavior: value));
    await _writeAux(_kAuxGateStopBehavior, value.name);
  }

  // ── 对齐默认方案 ──

  /// LEGACY: records the (now unused) persisted default alignment.
  ///
  /// The automatic rule ([resolveAutoAlignAnchor]) decides every fresh anchor,
  /// so the UI no longer offers a choice and nothing reads this. It is kept —
  /// along with the `bg.alignDefault` AUX row — so an upgraded install keeps
  /// the value (no migration) and the settings row keeps matching.
  Future<void> setAlignDefault(BgAlignDefault value) async {
    set(state.copyWith(alignDefault: value));
    await _writeAux(_kAuxAlignDefault, value.key);
  }

  // ── 作用范围: 仅当前 / 智能 / 全部 ──

  /// Records the 作用范围 preference. Persisted via AUX; the cold load only
  /// honours it while [scopePersist] is on.
  Future<void> setApplyScope(BgApplyScope scope) async {
    set(state.copyWith(
      applyScope: scope,
      scopeAnchorKey: scope == BgApplyScope.all ? null : state.scopeAnchorKey,
    ));
    await _writeAux(_kAuxApplyScope, scope.name);
  }

  /// Whether the 作用范围 choice survives a restart ("跨重启保存").
  Future<void> setScopePersist(bool value) async {
    set(state.copyWith(scopePersist: value));
    await _writeAux(
      _kAuxScopePersist,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  /// What a「仅当前」re-activation lands on (same bg / next bg). `bg.reactivateMode`.
  Future<void> setBgReactivateMode(BgReactivateMode value) async {
    set(state.copyWith(bgReactivateMode: value));
    await _writeAux(_kAuxReactivateMode, value.name);
  }

  /// Anchors a non-`all` run to [mediaKey].
  void setScopeAnchor(String? mediaKey) {
    set(state.copyWith(scopeAnchorKey: mediaKey));
  }

  /// Quick-bar "对当前": applies 副音 to [mediaKey] and RESUME on it.
  ///
  /// Re-anchors a [BgApplyScope.currentOnly] run to [mediaKey] so the switch
  /// reflects reality after a foreground media switch — without this the
  /// anchor stayed on the old media and the toggle could never report "on"
  /// again (第 4 轮问题 2: "点一次就丢目标").
  ///
  /// [autoplay] follows the foreground's live transport when this is an
  /// automatic (scope/saved-pairing) entry: a paused foreground must not be
  /// force-resumed by the auto-apply.
  /// [keepQueueProgress] is the AUTOMATIC entry (作用范围 auto-start / a saved
  /// pairing): the pair re-engages on a NEW foreground media, but the 副音 queue
  /// keeps the position it had already reached. The two runtimes are two
  /// independent normal players that share only an anchor, a mix and "which fg
  /// gets 副音", so re-pointing AT a media must not rewind what 副音 played. Only
  /// the ALIGNMENT is re-derived — a new fg needs a new anchor.
  ///
  /// Keeping progress never means keeping a COLLISION: a landing on the media's
  /// own file plays it on both engines, so the landing goes through
  /// [_keepProgressLandingIndex].
  void applyToCurrent(
    String? mediaKey, {
    bool autoplay = true,
    bool keepQueueProgress = false,
  }) {
    if (!state.enabled || mediaKey == null || mediaKey.isEmpty) return;
    if (!keepQueueProgress) {
      set(_asAppliedToCurrent(state, mediaKey, autoplay: autoplay));
      // Explicit "use bg for THIS fg": clear the old queue progress and
      // re-align instead of continuing mid-queue.
      restartForCurrent();
      return;
    }
    set(_restartPairForNewFg(
      _asAppliedToCurrent(state, mediaKey, autoplay: autoplay),
    ).copyWith(
      currentIndex: _keepProgressLandingIndex(state),
    ));
  }

  /// The landing of an AUTOMATIC re-pairing: today's queue position, made
  /// playable against the media being opened.
  ///
  /// The same-file guard is the reason this exists. Every other landing path
  /// ([step] / [jumpTo] / [openGate] / [restartForCurrent]) refuses to park 副音
  /// on the foreground's own file, honouring `allowSameFgBgFile`; the automatic
  /// entry used to keep `currentIndex` blind, so a media whose saved pairing
  /// auto-started while that very media was the 副音 track on the air played one
  /// file twice.
  ///
  /// The queue still "keeps going" rather than rewinding: the search moves
  /// FORWARD from the recorded position and wraps, because a skip is a landing
  /// decision, not a playback step — [BackgroundPlaybackState.bgRepeat] governs
  /// natural stepping, and consulting it here would strand 仅当前 + `Repeat.none`
  /// users on the colliding entry with nothing else to sound. A queue where every
  /// entry collides (the single-file pool) keeps the position, the same verdict
  /// [step] reaches.
  ///
  /// An index that is not a valid offset into the loaded window has no progress
  /// to keep (the queue was replaced since): that lands through
  /// [BackgroundQueueLogic.pickStartIndex], like every other entry point, instead
  /// of leaving `-1`, which the runtime reads as "no target" and stops the engine
  /// on.
  int _keepProgressLandingIndex(BackgroundPlaybackState s) {
    final queue = s.queue;
    if (queue.isEmpty) return -1;
    final String? excluded = excludedForegroundKey();
    if (excluded == null) {
      return s.currentIndex >= 0 && s.currentIndex < queue.length
          ? s.currentIndex
          : BackgroundQueueLogic.pickStartIndex(queue: queue);
    }
    final int current = s.currentIndex;
    if (current >= 0 && current < queue.length) {
      for (var i = 0; i < queue.length; i++) {
        final int at = (current + i) % queue.length;
        if (backgroundMediaKey(queue[at]) != excluded) return at;
      }
      return current;
    }
    return BackgroundQueueLogic.pickStartIndex(
      queue: queue,
      excludedKey: excluded,
    );
  }

  /// The flags "副音 now applies to [mediaKey]" writes: the user's opt-out is
  /// lifted for it, the gate opens, and every handed-back latch is cleared. The
  /// queue itself is untouched — whether it restarts is the caller's decision
  /// ([applyToCurrent] / [restartForCurrent]).
  BackgroundPlaybackState _asAppliedToCurrent(
    BackgroundPlaybackState s,
    String mediaKey, {
    required bool autoplay,
  }) {
    final next = Set<String>.of(s.bgOffMediaKeys)..remove(mediaKey);
    return s.copyWith(
      bgOffMediaKeys: next,
      gateOpen: true,
      bgOutOfScope: false,
      bgQueueEnded: false,
      bgAutoPlay: autoplay,
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      scopeAnchorKey: s.applyScope == BgApplyScope.currentOnly
          ? mediaKey
          : s.scopeAnchorKey,
    );
  }

  /// The session teardown a NEW foreground media always needs, whatever happens
  /// to the queue: the previous fg's offset/anchors describe media that is no
  /// longer playing, a mapped override belongs to the old fg, and a terminal
  /// (exhausted) run must resume normal ducking. [bgRunSeq] is bumped so the
  /// runtime observer re-applies the automatic anchoring rule against the new fg.
  BackgroundPlaybackState _restartPairForNewFg(BackgroundPlaybackState s) =>
      s.copyWith(
        bgRunSeq: s.bgRunSeq + 1,
        bgExhausted: false,
        bgOutOfScope: false,
        bgQueueEnded: false,
        alignOffsetMs: null,
        alignVirtualOffsetMs: null,
        alignOffsetAnchorIndex: null,
        alignOffsetAnchorKey: null,
        mappedFile: null,
        mappedRate: null,
        mappedFgPercent: null,
        mappedBgPercent: null,
        mappedSilenceOn: false,
        mappedExitAdvanced: false,
      );

  /// Scope observer's ONE write of the session "out of scope" state.
  ///
  /// Kept as a single flag (rather than retargeting [controlTarget] at every
  /// call site) so the routing PREFERENCE survives: leaving the anchored media
  /// only makes the pair inactive, and coming back restores exactly the target
  /// the user had before. No-op on an unchanged value (avoids rebuild storms —
  /// the observer re-runs on every media key change).
  void setOutOfScope(bool value) {
    if (state.bgOutOfScope == value) return;
    set(state.copyWith(bgOutOfScope: value));
  }

  /// 副音 left its anchored media — pause but keep the subsystem alive.
  void pauseForScope() {
    if (!state.enabled) return;
    set(state.copyWith(bgAutoPlay: false, bgOutOfScope: true));
  }

  /// 副音 came back to its anchored media — resume. Suppressed while the user
  /// gate is closed: an explicit stop must survive every scope and media switch
  /// until the gate is opened again.
  ///
  /// [play] is the foreground's live transport: a return to the anchor while
  /// the video is paused opens nothing to sound (the transport mirror owns the
  /// later resume).
  void resumeForScope({bool play = true}) {
    if (!state.enabled || !state.gateOpen) return;
    set(state.copyWith(
        bgAutoPlay: play,
        bgOutOfScope: false,
        bgSuspendedByFakeCut: false,
        fakeCutHeldRouting: false));
  }

  // ── 虚拟剪播 (virtual cut) 临时停用 ──

  /// Suspends 副音 while the foreground plays a 虚拟剪播 cut.
  ///
  /// The cut owns the picture AND the timeline (virtual milliseconds that mean
  /// nothing on the 副音 side), so the pair must not stay linked — but this is a
  /// TEMPORARY, per-media suspension, never a user preference:
  ///  * it is not written to [BackgroundPlaybackState.bgOffMediaKeys] (which is
  ///    the user's explicit "close 副音 for this media" and must survive);
  ///  * [BackgroundPlaybackState.bgSuspendedByFakeCut] remembers whether 副音 was
  ///    actually sounding, so [resumeAfterFakeCut] can restore exactly that and
  ///    a user pause is never undone;
  ///  * the controls and the picture are handed back to the video: with 副音
  ///    silent, a control target on it would only frame a dead engine and hide
  ///    the cut picture (`displayTarget`).
  void suspendForFakeCut() {
    if (!state.enabled) return;
    // A run that was actually sounding must come back; a paused one must stay
    // paused. Computed BEFORE the transport is silenced, and OR-ed with an
    // earlier suspension: a second cut (A(cut) → B(cut)) re-enters this method
    // with `bgAutoPlay` already false, and recomputing from it alone DROPPED the
    // memory — leaving the cut never resumed 副音 at all.
    final bool sounding = state.gateOpen && state.bgAutoPlay;
    // The routing this call is about to hand back to the video. Remembered so
    // [resumeAfterFakeCut] can undo it (a bg-master run must come back as bg).
    final bool handBack = state.controlTarget != ControlTarget.foreground ||
        state.displayTarget != ControlTarget.foreground;
    // Idempotent: nothing to silence, nothing to remember, nothing to hand back.
    if (!sounding &&
        !state.bgSuspendedByFakeCut &&
        !state.fakeCutHeldRouting &&
        !handBack) {
      return;
    }
    // A second cut must not overwrite the memory with the already-handed-back
    // foreground pair.
    final bool holdRouting = state.fakeCutHeldRouting || handBack;
    set(state.copyWith(
      // Remember the interruption ONLY when 副音 was actually sounding: a run
      // the user had paused must stay paused after the cut.
      bgSuspendedByFakeCut: state.bgSuspendedByFakeCut || sounding,
      fakeCutHeldRouting: holdRouting,
      controlTargetBeforeFakeCut: state.fakeCutHeldRouting
          ? state.controlTargetBeforeFakeCut
          : state.controlTarget,
      displayTargetBeforeFakeCut: state.fakeCutHeldRouting
          ? state.displayTargetBeforeFakeCut
          : state.displayTarget,
      bgAutoPlay: false,
      controlTarget: ControlTarget.foreground,
      displayTarget: ControlTarget.foreground,
    ));
  }

  /// The foreground left the 虚拟剪播 video: restore the transport and the routing a
  /// cut interrupted.
  ///
  /// No-op unless something was actually remembered ([bgSuspendedByFakeCut] for
  /// the transport, [fakeCutHeldRouting] for the controls/picture) and the gate
  /// is still open, so an explicit stop keeps its meaning. A cut that silenced
  /// nothing but still moved the controls back to the video is restored too.
  void resumeAfterFakeCut({bool play = true}) {
    final bool restoreTransport = state.bgSuspendedByFakeCut;
    final bool restoreRouting = state.fakeCutHeldRouting;
    if (!restoreTransport && !restoreRouting) return;
    final bool canSound = restoreTransport && state.enabled && state.gateOpen;
    set(state.copyWith(
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      bgOutOfScope: false,
      bgAutoPlay: canSound ? play : state.bgAutoPlay,
      controlTarget: restoreRouting
          ? state.controlTargetBeforeFakeCut
          : state.controlTarget,
      displayTarget: restoreRouting
          ? state.displayTargetBeforeFakeCut
          : state.displayTarget,
      controlTargetBeforeFakeCut: ControlTarget.foreground,
      displayTargetBeforeFakeCut: ControlTarget.foreground,
    ));
  }

  /// 关闭副音（仅当前）: this media opts out of 副音.
  ///
  /// Independent of the all-media scope — other media keep using 副音, and the
  /// 「全部」row keeps offering to enable (第 3 轮问题 1/2).
  ///
  /// The controls are handed back to the video as well: with nothing playing on
  /// 副音 for this media, leaving the bar targeted at it only produced a frame
  /// around a silent engine — the user pressed "close" and saw nothing close.
  void closeScopeForMedia(String? mediaKey) {
    if (!state.enabled || mediaKey == null || mediaKey.isEmpty) return;
    set(state.copyWith(
      bgOffMediaKeys: {...state.bgOffMediaKeys, mediaKey},
      bgAutoPlay: false,
      bgSuspendedByFakeCut: false,
      fakeCutHeldRouting: false,
      controlTarget: ControlTarget.foreground,
      // The picture is handed back too (same rule as stopGate/disable): a
      // closed pair must not keep showing the 副音 surface.
      displayTarget: ControlTarget.foreground,
    ));
  }

  /// Focuses the shared controls on 副音 (used when the user explicitly turns
  /// a scope ON — 第 3 轮问题 4). No-op while the gate is closed: deactivation
  /// owns the foreground target, and the retarget UI is greyed there anyway.
  void setControlTarget(ControlTarget target) {
    if (!state.enabled || !state.gateOpen) return;
    if (state.controlTarget == target) return;
    set(state.copyWith(controlTarget: target));
  }

  // ── 进度锁定 (第 3 轮问题 3) ──

  /// Whether a foreground seek drags 副音 with it (`bg.seekLink`).
  Future<void> setSeekLink(BgSeekLink value) async {
    set(state.copyWith(seekLink: value));
    await _writeAux(_kAuxSeekLink, value.name);
  }

  /// How much of the transport mirrors the foreground (`bg.lockLevel`).
  Future<void> setLockLevel(BgLockLevel value) async {
    set(state.copyWith(lockLevel: value));
    await _writeAux(_kAuxLockLevel, value.name);
  }

  /// 换集行为: whether a user step on 副音 also moves the foreground
  /// (`bg.stepMode`). Independent of the seek-link axis.
  Future<void> setStepMode(BgStepMode value) async {
    set(state.copyWith(stepMode: value));
    await _writeAux(_kAuxStepMode, value.name);
  }

  /// Side-type align dial: which ring hosts the foreground media.
  Future<void> setAlignRingAssignment(AlignRingAssignment value) async {
    set(state.copyWith(alignRingAssignment: value));
    await MetaSettingsModule.saveDialRingRow(_kAuxAlignRing, value.name);
  }

  /// Flip the foreground ring between inner and outer radius.
  Future<void> toggleAlignRingAssignment() => setAlignRingAssignment(
        state.alignRingAssignment == AlignRingAssignment.fgInner
            ? AlignRingAssignment.fgOuter
            : AlignRingAssignment.fgInner,
      );

  /// Remembered "start at this share" (%) for the alignment prompt.
  Future<void> setAlignPercent(int percent) async {
    final v = percent.clamp(0, 100);
    set(state.copyWith(alignPercent: v));
    await _writeAux(
      _kAuxAlignPercent,
      ValueCodec.encode(SettingValueType.int, v),
    );
  }

  /// Remaining-副音 threshold (seconds) below which the alignment popup is
  /// raised (`bg.alignAutoPauseRemainSec`), clamped to 1..120. The popup is
  /// raised only under [BgExhaustedAction.stopRestoreFg]; under
  /// [BgExhaustedAction.nextBg] the continuation is automatic, so the runtime
  /// observer never interrupts playback with it (see `shouldRaiseAlignThreshold`).
  Future<void> setAlignAutoPauseRemainSec(int seconds) async {
    final v = clampAlignWarnRemainSec(seconds);
    set(state.copyWith(alignAutoPauseRemainSec: v));
    await _writeAux(
      _kAuxAlignAutoPauseSec,
      ValueCodec.encode(SettingValueType.int, v),
    );
  }

  /// What happens when the current 副音 file finishes (`bg.exhaustedAction`).
  Future<void> setBgExhaustedAction(BgExhaustedAction value) async {
    set(state.copyWith(
      bgExhaustedAction: value,
      // Picking "keep playing" clears a terminal restore so the pair resumes.
      bgExhausted: value == BgExhaustedAction.nextBg
          ? false
          : state.bgExhausted,
    ));
    await _writeAux(_kAuxExhaustedAction, value.name);
  }

  /// Marks the run terminal under [BgExhaustedAction.stopRestoreFg]: 副音 is
  /// stopped and the foreground returns to its own (un-ducked) volume. Session
  /// only, no write.
  void markBgExhausted() {
    if (!state.enabled) return;
    set(state.copyWith(bgExhausted: true, bgAutoPlay: false));
  }

  /// Clears the terminal restore (a new run/alignment resumes normal ducking).
  void clearBgExhausted() {
    if (!state.bgExhausted) return;
    set(state.copyWith(bgExhausted: false));
  }

  /// The run walked off the END of its queue (`Repeat.none`): 副音 has nothing
  /// left to sound, so the pair hands the controls/picture back to the video
  /// while keeping the run alive (a step back or a row tap immediately
  /// re-activates it — no two-step manual retarget needed).
  void markBgQueueEnded() {
    if (!state.enabled || state.bgQueueEnded) return;
    set(state.copyWith(bgQueueEnded: true, bgAutoPlay: false));
  }

  /// Physical minimum length of an A–B segment (`bg.minSegmentSpanMs`), in
  /// milliseconds. Clamped to 100..5000 — below 100 ms a segment is not
  /// perceptible, and a larger minimum would swallow most segments.
  Future<void> setMinSegmentSpanMs(int ms) async {
    final v = ms.clamp(kMinMinSegmentSpanMs, kMaxMinSegmentSpanMs);
    set(state.copyWith(minSegmentSpanMs: v));
    await _writeAux(
      _kAuxMinSegmentSpanMs,
      ValueCodec.encode(SettingValueType.int, v),
    );
  }

  /// Whether P keeps a window's maximum length when a reverse drag reaches the
  /// boundary-hit point (`bg.pAlignKeepMaxLength`). True carries the window off
  /// the boundary; false keeps re-mapping the other end.
  Future<void> setPAlignKeepMaxLength(bool value) async {
    set(state.copyWith(pAlignKeepMaxLength: value));
    await _writeAux(
      _kAuxPAlignKeepMaxLength,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  /// Which handles spend a bundled pile before translating
  /// (`bg.stickyConsume`). Orthogonal to [setPAlignKeepMaxLength]: this decides
  /// WHETHER a drag spends a pile, that one decides HOW FAR (seal or zero).
  Future<void> setStickyConsume(BgStickyConsume value) async {
    set(state.copyWith(stickyConsume: value));
    await _writeAux(_kAuxStickyConsume, value.name);
  }

  /// APB foreground zoom multiplier (`bg.fgWindowZoom`): the align editor shows
  /// `zoom × bgDur` of foreground so the A–B mapping stays readable. Clamped to
  /// 1.0..10.0; 1.0 disables the zoom.
  Future<void> setFgWindowZoom(double zoom) async {
    final v = zoom.clamp(FgDisplayWindowMath.kMinZoom,
        FgDisplayWindowMath.kMaxZoom);
    set(state.copyWith(fgWindowZoom: v));
    await _writeAux(
      _kAuxFgWindowZoom,
      ValueCodec.encode(SettingValueType.double, v),
    );
  }

  /// Whether the q handle's pan pushes the mapping at the A/B boundary
  /// (`bg.fgWindowPushBg`). False clamps the pan; true slides the alignment.
  Future<void> setFgWindowPushBg(bool value) async {
    set(state.copyWith(fgWindowPushBg: value));
    await _writeAux(
      _kAuxFgWindowPushBg,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  /// Snap-to-saved-boundary (卡值） mode (`bg.snapEnabled`): A / P / B stop
  /// exactly at saved segment boundaries like at the 0% / 100% ends.
  Future<void> setSnapEnabled(bool value) async {
    set(state.copyWith(snapEnabled: value));
    await _writeAux(
      _kAuxSnapEnabled,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  /// How many recently released snap walls stay passable
  /// (`bg.snapReleaseLimit`). Clamped to 1..10000.
  Future<void> setSnapReleaseLimit(int n) async {
    final v = n.clamp(
        SegmentSnap.kMinReleaseLimit, SegmentSnap.kMaxReleaseLimit);
    set(state.copyWith(snapReleaseLimit: v));
    await _writeAux(
      _kAuxSnapReleaseLimit,
      ValueCodec.encode(SettingValueType.int, v),
    );
  }

  /// 跨视频开关 (新列表项): what 副音 does when the foreground moves to a new
  /// LIST ITEM (real media or a whole virtual-merged item). `bg.itemSwitch`.
  Future<void> setBgItemSwitch(BgCrossAction value) async {
    set(state.copyWith(bgItemSwitch: value));
    await _writeAux(_kAuxItemSwitch, value.name);
  }

  /// 跨视频开关 (虚拟视频内部切段): what 副音 does when a virtual video switches
  /// to a different physical segment. `bg.segmentSwitch`.
  Future<void> setBgSegmentSwitch(BgCrossAction value) async {
    set(state.copyWith(bgSegmentSwitch: value));
    await _writeAux(_kAuxSegmentSwitch, value.name);
  }

  /// Session-only VM-session flag published by the VM link, so a VM block
  /// switch is never mistaken for a real list-item change. Never persisted.
  void setVmSessionActive(bool value) {
    if (state.vmSessionActive == value) return;
    set(state.copyWith(vmSessionActive: value));
  }

  /// How 作用范围「仅当前」reads a Virtual Merge foreground (`bg.vmScopeMode`).
  Future<void> setBgVmScopeMode(BgVmScopeMode value) async {
    set(state.copyWith(bgVmScopeMode: value));
    await _writeAux(_kAuxVmScopeMode, value.name);
  }

  /// Session-only 作用范围 identity published by the VM link (see
  /// [BackgroundPlaybackState.vmScopeKeyOverride]). Never persisted: it is
  /// meaningless outside the live VM session that owns it.
  void setVmScopeOverride(String? key) {
    final next = (key == null || key.isEmpty) ? null : key;
    if (state.vmScopeKeyOverride == next) return;
    set(state.copyWith(vmScopeKeyOverride: next));
  }

  /// Restarts the runtime observer's per-run alignment chain — called when a
  /// VM block with a SAVED mapping is left, so the following blocks re-align
  /// from 00:00 instead of chaining onto the mapped block.
  void bumpVmAlignReset() {
    set(state.copyWith(vmAlignResetSeq: state.vmAlignResetSeq + 1));
  }

  /// Records a per-segment override of the wholeVirtual tiled plan for THIS
  /// app launch only (align-dialog pick, mapping-editor save, or a
  /// dialog-confirmed manual bg switch on that segment). Empty keys are
  /// refused; session-only, so no persistence write. Bumps [vmTiledSeq] so
  /// the VM link re-resolves the entrance target.
  void recordVmTiledOverride(String segmentKey, VmTiledSlot slot) {
    if (segmentKey.isEmpty) return;
    set(state.copyWith(
      vmTiledOverrides: {...state.vmTiledOverrides, segmentKey: slot},
      vmTiledSeq: state.vmTiledSeq + 1,
    ));
  }

  /// Drops every tiled-plan override — called when the VM session ends or a
  /// different virtual item is entered without carrying overrides over.
  void clearVmTiledOverrides() {
    if (state.vmTiledOverrides.isEmpty) return;
    set(state.copyWith(
      vmTiledOverrides: const <String, VmTiledSlot>{},
      vmTiledSeq: state.vmTiledSeq + 1,
    ));
  }

  /// Lock-mapping rollover: a foreground seek that maps onto a DIFFERENT 副音
  /// file. Selects the queue entry and queues a one-shot seek the scope lands
  /// once that file has opened. Same-file targets never come through here.
  Future<void> requestLockTarget({
    required int index,
    required int targetMs,
  }) async {
    if (!state.enabled) return;
    if (index < 0 || index >= state.queue.length) return;
    // Session-only fields — nothing persistent changed, so skip the write.
    // A lock rollover is a SYSTEM seek (same shape as a tiled entrance):
    // raise the system-seek seq so the runtime observer swallows the landing
    // instead of mirroring it back onto the foreground.
    set(state.copyWith(
      currentIndex: index,
      lockTargetIndex: index,
      lockSeekTargetMs: targetMs < 0 ? 0 : targetMs,
      lockSeekSeq: state.lockSeekSeq + 1,
      bgSystemSeekSeq: state.bgSystemSeekSeq + 1,
    ));
    // A lock rollover IS a queue move: record the position so a restart
    // resumes on the track the lock is actually on, and so the next reconcile
    // window matches the live item. Session-only state; the write is
    // best-effort (see [_persistCurrentOccurrence]) and awaited so a caller
    // that needs the record settled can await this method.
    await _persistCurrentOccurrence();
  }

  /// Commits one projected slider release: re-pins the pair offset to the
  /// dropped landing AND moves the queue there, in one state write.
  ///
  /// [requestLockTarget] alone leaves the offset untouched, and the projection
  /// is a pure function of (foreground moment, offset): the bar would spring
  /// back to the pre-drag landing. Both offset forms are written together so
  /// the runtime's pin effect re-derives the same virtual value instead of
  /// overwriting the pin with a stale file-local one.
  ///
  /// Returns whether the landing was accepted: false means nothing was
  /// written (the run is off or the index left the queue), so the caller must
  /// not keep showing the dropped point.
  Future<bool> requestProjectedSeek({
    required int index,
    required int targetMs,
    required int fileLocalOffsetMs,
    required int virtualOffsetMs,
    required String anchorKey,
  }) async {
    if (!state.enabled) return false;
    if (index < 0 || index >= state.queue.length) return false;
    set(state.copyWith(
      currentIndex: index,
      lockTargetIndex: index,
      lockSeekTargetMs: targetMs < 0 ? 0 : targetMs,
      lockSeekSeq: state.lockSeekSeq + 1,
      bgSystemSeekSeq: state.bgSystemSeekSeq + 1,
      alignOffsetMs: fileLocalOffsetMs,
      alignVirtualOffsetMs: virtualOffsetMs,
      alignOffsetAnchorIndex: index,
      alignOffsetAnchorKey: anchorKey,
      alignOffsetSeq: state.alignOffsetSeq + 1,
    ));
    await _persistCurrentOccurrence();
    return true;
  }

  // ── 快速控制栏 (第 3 轮问题 5) ──

  Future<void> setQuickBarEnabled(bool value) async {
    set(state.copyWith(
      quickBarEnabled: value,
      // Hiding the bar must not leave a dangling floating card behind — its
      // opener is gone, and the card is only reachable from the bar.
      openQuickPanel: value ? state.openQuickPanel : BgQuickPanel.none,
    ));
    await _writeAux(
      _kAuxQuickBar,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  Future<void> setQuickBarAlign(BgQuickBarAlign value) async {
    set(state.copyWith(quickBarAlign: value));
    await _writeAux(_kAuxQuickBarAlign, value.name);
  }

  // ── 快速栏浮窗 (第 4 轮问题 3/4) ──

  /// Opens one non-modal quick card (closing any other). Session-only.
  void showQuickPanel(BgQuickPanel panel) {
    if (!state.enabled) return;
    if (state.openQuickPanel == panel) return;
    set(state.copyWith(openQuickPanel: panel));
  }

  /// Closes whichever quick card is open.
  void closeQuickPanel() {
    if (state.openQuickPanel == BgQuickPanel.none) return;
    set(state.copyWith(openQuickPanel: BgQuickPanel.none));
  }

  /// Quick-button behavior: opens [panel], or closes it when already open.
  void toggleQuickPanel(BgQuickPanel panel) {
    if (state.openQuickPanel == panel) {
      closeQuickPanel();
      return;
    }
    showQuickPanel(panel);
  }

  // ── 时长探测 (副音队列的 duration 解析) ──

  /// Publishes one duration probe pass's outcome for the CURRENT queue.
  ///
  /// [failed] are the keys the probe could not resolve (or whose write-back hit
  /// no `media_nodes` row); [unknown] are the keys still missing a duration
  /// (probe in flight, or a network storage the probe skips). The queue list
  /// flags the two differently and the position mapping stands down for both.
  /// Session-only, no write.
  void setBgDurationProbeState({
    required Set<String> failed,
    required Set<String> unknown,
    required bool probing,
  }) {
    final same = state.bgDurationFailedKeys.length == failed.length &&
        state.bgDurationFailedKeys.containsAll(failed) &&
        state.bgDurationUnknownKeys.length == unknown.length &&
        state.bgDurationUnknownKeys.containsAll(unknown) &&
        state.bgDurationProbing == probing;
    if (same) return;
    set(state.copyWith(
      bgDurationFailedKeys: Set<String>.unmodifiable(failed),
      bgDurationUnknownKeys: Set<String>.unmodifiable(unknown),
      bgDurationProbing: probing,
      // A FINISHED pass may have written durations back to `media_nodes`: the
      // runtime observer re-reads the queue through this seq (the write-back
      // does not change the queue, which is what its duration read is keyed on).
      bgDurationResolvedSeq: probing
          ? state.bgDurationResolvedSeq
          : state.bgDurationResolvedSeq + 1,
    ));
  }

  /// 「重新读取时长」: forget [mediaKey]'s failure and ask the probe observer for
  /// one more pass (the failed-set entry would otherwise suppress a retry).
  /// Session-only, no write.
  void retryBgDuration(String mediaKey) {
    if (mediaKey.isEmpty) return;
    final failed = Set<String>.of(state.bgDurationFailedKeys)..remove(mediaKey);
    final unknown = Set<String>.of(state.bgDurationUnknownKeys)..remove(mediaKey);
    set(state.copyWith(
      bgDurationFailedKeys: failed,
      bgDurationUnknownKeys: unknown,
      bgDurationProbeSeq: state.bgDurationProbeSeq + 1,
    ));
  }

  /// Whether starting 副音 takes the shared controls (第 3 轮追加需求).
  ///
  /// Turning it OFF while 副音 currently owns the bar hands the controls back
  /// immediately — that is what the preference's description promises ("关闭
  /// 则仍控制视频"); leaving them on a 副音 the user just opted out of framing
  /// reproduced the original "control bar drives a dead engine" report.
  Future<void> setAutoFocusControl(bool value) async {
    set(state.copyWith(
      autoFocusControl: value,
      controlTarget: !value && state.bgUiTarget
          ? ControlTarget.foreground
          : state.controlTarget,
    ));
    await _writeAux(
      _kAuxAutoFocus,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  // ── Display target (sub_media §5.3) ──

  /// Flips which engine's picture the surface shows — independent of
  /// [BackgroundPlaybackState.controlTarget]. No-op while the gate is closed:
  /// deactivation owns the foreground picture.
  Future<void> cycleDisplayTarget() async {
    if (!state.enabled || !state.gateOpen) return;
    set(state.copyWith(
      displayTarget: state.displayTarget == ControlTarget.background
          ? ControlTarget.foreground
          : ControlTarget.background,
    ));
  }

  Future<void> setDisplayTarget(ControlTarget target) async {
    if (!state.enabled || !state.gateOpen) return;
    set(state.copyWith(displayTarget: target));
  }

  // ── Volume ratio (sub_media §5.5) ──

  /// Clears/restores "use the saved ratio" (false = both sides at master).
  Future<void> setVolumeRatioEnabled(bool value) async {
    set(state.copyWith(volumeRatioEnabled: value));
    await _writeAux(
      _kAuxRatioEnabled,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  /// Meta switch: true = the ratio dialog commits only on Save; false = live
  /// drag, committed when the finger lifts.
  Future<void> setRatioExplicitSave(bool value) async {
    set(state.copyWith(ratioExplicitSave: value));
    await _writeAux(
      _kAuxRatioExplicit,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  Future<void> setRatioScope(RatioScope value) async {
    set(state.copyWith(ratioScope: value));
    await _writeAux(_kAuxRatioScope, value.name);
  }

  /// Writes the GLOBAL pair (also edited by the float panel's two tracks).
  Future<void> setGlobalRatio(MediaRatio ratio) async {
    final clamped = MediaRatio(
      fgPercent: ratio.fgPercent.clamp(0, 100),
      bgPercent: ratio.bgPercent.clamp(0, 100),
    );
    set(state.copyWith(
      fgVolumePercent: clamped.fgPercent,
      bgVolumePercent: clamped.bgPercent,
    ));
    await save(state);
  }

  /// Writes the per-media override for [mediaKey] (仅当前 scope).
  Future<void> setMediaRatio(String mediaKey, MediaRatio ratio) async {
    if (mediaKey.isEmpty) return;
    final clamped = MediaRatio(
      fgPercent: ratio.fgPercent.clamp(0, 100),
      bgPercent: ratio.bgPercent.clamp(0, 100),
    );
    set(state.copyWith(
      perMediaRatio: {...state.perMediaRatio, mediaKey: clamped},
    ));
    await _writeAux(
      '$_kAuxRatioItemPrefix$mediaKey',
      ValueCodec.encode(SettingValueType.json, clamped.toJson()),
    );
  }

  /// Drops the per-media override so the media falls back to the global pair.
  Future<void> clearMediaRatio(String mediaKey) async {
    if (mediaKey.isEmpty) return;
    final next = Map<String, MediaRatio>.of(state.perMediaRatio)
      ..remove(mediaKey);
    set(state.copyWith(perMediaRatio: next));
    await _deleteAux('$_kAuxRatioItemPrefix$mediaKey');
  }

  /// Writes [ratio] to whichever layer [BackgroundPlaybackState.ratioScope]
  /// currently points at — the shared edit path of the float panel tracks and
  /// the ratio dialog.
  Future<void> applyRatio({
    required String? fgKey,
    required MediaRatio ratio,
  }) async {
    if (state.ratioScope == RatioScope.current &&
        fgKey != null &&
        fgKey.isNotEmpty) {
      await setMediaRatio(fgKey, ratio);
      return;
    }
    await setGlobalRatio(ratio);
  }

  // ── Mapping timeline commands (E 节; executed by the scope effects) ──

  Future<void> setMappingEnabled(bool value) async {
    if (!value && state.enabled) {
      if (state.mappedFile != null) {
        // Turning the switch off mid-segment = leaving a playMedia segment:
        // natural advances once and resumes.
        await exitMappedNatural();
      } else if (state.mappedSilenceOn) {
        // Leaving a silence segment: resume the paused natural file.
        await resumeNatural();
      }
    }
    set(state.copyWith(mappingEnabled: value));
    await _writeAux(
      _kAuxUseSavedMapping,
      ValueCodec.encode(SettingValueType.bool, value),
    );
  }

  Future<void> setIgnoreNoBg(bool value) async {
    if (!state.enabled) return;
    set(state.copyWith(ignoreNoBg: value));
    await save(state);
  }

  /// Enters a playMedia segment: bg opens [file] at [targetMs], plays with
  /// the segment's alignment [rate], while the natural queue keeps its index.
  Future<void> enterMappedSegment(
    FileItem file, {
    required int targetMs,
    required double rate,
    int? fgPercent,
    int? bgPercent,
  }) async {
    if (!state.enabled) return;
    set(state.copyWith(
      mappedFile: file,
      mappedExitAdvanced: false,
      mappedSilenceOn: false,
      mappedRate: rate,
      mappedFgPercent: fgPercent,
      mappedBgPercent: bgPercent,
      bgAutoPlay: true,
      mappedSeekTargetMs: targetMs,
      mappedSeekSeq: state.mappedSeekSeq + 1,
    ));
  }

  /// Proportional reposition inside the ACTIVE mapped segment.
  Future<void> requestMappedSeek(int targetMs) async {
    if (!state.enabled || state.mappedFile == null) return;
    if (targetMs < 0) targetMs = 0;
    set(state.copyWith(
      mappedSeekTargetMs: targetMs,
      mappedSeekSeq: state.mappedSeekSeq + 1,
    ));
  }

  /// Silence segment: pause bg in place (natural index untouched).
  Future<void> silenceHold() async {
    if (!state.enabled) return;
    set(state.copyWith(mappedSilenceOn: true, bgAutoPlay: false));
  }

  /// Leaving silence back to a gap: resume the paused natural file.
  Future<void> resumeNatural() async {
    if (!state.enabled) return;
    set(state.copyWith(mappedSilenceOn: false, bgAutoPlay: true));
  }

  /// User stepped/jumped the 副音 queue while a mapped playMedia segment owned
  /// the audible output: drop the override WITHOUT advancing (the caller
  /// advances exactly once itself) and latch the segment as aborted, so the
  /// scope will not re-enter it — or step again on exit — while the
  /// foreground stays inside. Transport flags are inherited untouched, so the
  /// newly opened natural file keeps the current play/pause state.
  void _abandonMappedForUserStep() {
    set(state.copyWith(
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedExitAdvanced: true,
      mappedSilenceOn: false,
    ));
  }

  /// Leaving a playMedia segment for a `silence` segment: drop the mapped
  /// override in place (abort latch, natural index untouched) — silence only
  /// pauses the runtime via [silenceHold], it never advances the queue.
  /// Contrast [exitMappedNatural], whose step belongs to the play → gap path.
  Future<void> exitMappedInPlace() async {
    if (!state.enabled) return;
    if (state.mappedFile == null) return;
    _abandonMappedForUserStep();
  }

  /// Leaving a playMedia segment (natural next, per §13 semantics) — or the
  /// mapped file finished early inside the segment (abort path).
  Future<void> exitMappedNatural() async {
    if (!state.enabled) return;
    // Advance the natural queue once, then hand back to natural playback.
    await step(forward: true, excludedKey: excludedForegroundKey());
    set(state.copyWith(
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedExitAdvanced: true,
      mappedSilenceOn: false,
      bgAutoPlay: true,
    ));
  }

  /// Natural end of the mapped file BEFORE the segment window completes:
  /// advance once and mark the segment aborted (host won't re-enter it while
  /// the foreground stays inside).
  Future<void> mappedCompletionEarly() async {
    if (!state.enabled) return;
    await step(forward: true, excludedKey: excludedForegroundKey());
    set(state.copyWith(
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedExitAdvanced: true,
      mappedSilenceOn: false,
      bgAutoPlay: true,
    ));
  }

  /// Drops the E 節 override (a mapped file, or a silence hold) WITHOUT
  /// advancing the natural queue and WITHOUT touching transport.
  ///
  /// Used when the pair stops applying to the current media (scope exit, 虚拟剪播):
  /// [exitMappedNatural] would `step` the queue and [resumeNatural] would set
  /// `bgAutoPlay` true — both undo the scope pause. The override itself is
  /// media-scoped, so it is simply forgotten; re-entering scope re-evaluates the
  /// timeline from scratch.
  Future<void> dropMappedOverride() async {
    if (!state.enabled) return;
    if (state.mappedFile == null && !state.mappedSilenceOn) return;
    set(state.copyWith(
      mappedFile: null,
      mappedRate: null,
      mappedFgPercent: null,
      mappedBgPercent: null,
      mappedSilenceOn: false,
      mappedExitAdvanced: false,
    ));
  }

  /// Host clears the abort latch once the foreground leaves the aborted
  /// segment (re-entry becomes legal again).
  Future<void> clearMappedExitLatch() async {
    if (!state.enabled) return;
    set(state.copyWith(mappedExitAdvanced: false));
  }

  // ── Candidate sources are owned by the background SCENARIO ──
  // (see BackgroundScenarioPool); the store holds no source definition.

  Future<void> setRate(double value) async {
    if (value <= 0) return;
    set(state.copyWith(rate: value));
    await save(state);
  }

  /// Independent mute for the foreground volume track. Never affects 副音.
  Future<void> toggleFgMute() async {
    set(state.copyWith(fgMuted: !state.fgMuted));
    await save(state);
  }

  /// Independent mute for the 副音 volume track. Never affects the foreground.
  Future<void> toggleBgMute() async {
    set(state.copyWith(bgMuted: !state.bgMuted));
    await save(state);
  }

  /// User taps a queue row in the 副音 queue panel: start from [index] and
  /// autoplay. Only touches the background runtime; the foreground is never
  /// affected. [userInitiated] marks a MANUAL switch (see [step]).
  ///
  /// A row holding the foreground's own file is REFUSED ([BgJumpOutcome
  /// .refusedForegroundFile]) rather than opened on a second engine. It is
  /// still listed — it is the 音库 source for the next foreground — it simply
  /// cannot play at the same time as the video it came from. Lifting the guard
  /// is the user's call (`allowSameFgBgFile`).
  Future<BgJumpOutcome> jumpTo(int index, {bool userInitiated = false}) async {
    if (!state.enabled) return BgJumpOutcome.ignored;
    // SERIALIZED with step/jumpToOccurrence: a queue-row tap that arrives while
    // a slide is resolving must not race the slide's set (the later write used
    // to win, so the row the user actually tapped was lost).
    return _serializedMove(() async {
      if (index < 0 || index >= state.queue.length) {
        return BgJumpOutcome.ignored;
      }
      final excluded = excludedForegroundKey();
      if (excluded != null &&
          backgroundMediaKey(state.queue[index]) == excluded) {
        _log.i('jumpTo: refused — that file is the foreground right now');
        return BgJumpOutcome.refusedForegroundFile;
      }
      // A refused jump changes nothing, so the transport hold is armed only
      // here, once the move is certain: arming it earlier suppressed the
      // fg mirror until the next explicit transport for a no-op.
      BgTransportHold.instance.raise();
      // Same abandon-latch as [step]: a jump during a mapped segment swaps the
      // 副音 track without a second advance on segment exit.
      if (state.mappedFile != null) _abandonMappedForUserStep();
      // Session-only fields — nothing persistent changed, so skip the write.
      set(state.copyWith(
        currentIndex: index,
        bgAutoPlay: true,
        // NOT `bgOutOfScope: false`: whether the pair applies to the media on
        // screen is the scope observer's verdict, and clearing it here would
        // activate a 「仅当前」 run on a media it is not anchored to (the flag is
        // not one of that effect's dependencies, so nothing would correct it
        // until the next foreground switch). An in-scope jump leaves it false
        // already; an explicit re-activation goes through [openGate], which
        // re-anchors.
        bgQueueEnded: false,
        // A deliberate row pick RE-ACTIVATES a run parked by stopRestoreFg:
        // leaving the latch set made the engine sound muted (the duck gate reads
        // the pair as inactive) until a later alignment cleared it.
        bgExhausted: false,
        bgStepSeq: state.bgStepSeq + 1,
        bgUserAlignSeq:
            userInitiated ? state.bgUserAlignSeq + 1 : state.bgUserAlignSeq,
        userBgSwitchSeq:
            userInitiated ? state.userBgSwitchSeq + 1 : state.userBgSwitchSeq,
        userBgSwitchIndex: userInitiated ? index : state.userBgSwitchIndex,
      ));
      await _persistCurrentOccurrence();
      return BgJumpOutcome.jumped;
    });
  }

  /// User taps a scenario row in the 副音 browser: play the file at the row's
  /// GLOBAL scenario index, sliding the window onto it when it falls outside
  /// the window the runtime currently holds. Same-file guard as [jumpTo].
  Future<BgJumpOutcome> jumpToOccurrence({
    required int virtualIndex,
    required String mediaKey,
    bool userInitiated = false,
  }) async {
    if (!state.enabled) return BgJumpOutcome.ignored;
    if (virtualIndex < 0) return BgJumpOutcome.ignored;
    final excluded = excludedForegroundKey();
    if (excluded != null && excluded == mediaKey) {
      _log.i('jumpToOccurrence: refused — that file is the foreground now');
      return BgJumpOutcome.refusedForegroundFile;
    }
    // Same abandon-latch as [step]: a jump during a mapped segment swaps the
    // 副音 track without a second advance on segment exit.
    if (state.mappedFile != null) _abandonMappedForUserStep();
    // SERIALIZED like [step]: the window↔offset pair is derived from what the
    // previous move left behind, so a jump issued while a slide is resolving
    // lands on the row the user tapped instead of on a stale page.
    return _serializedMove(() async {
      final n = state.queue.length;
      final start = state.queueWindowStart;
      BgQueueWindow? slid;
      final int offset;
      final FileItem file;
      if (virtualIndex >= start && virtualIndex < start + n) {
        offset = virtualIndex - start;
        file = state.queue[offset];
      } else {
        final w = await _resolveWindowContaining(virtualIndex);
        if (w == null) return BgJumpOutcome.ignored;
        offset = virtualIndex - w.start;
        if (offset < 0 || offset >= w.files.length) {
          return BgJumpOutcome.ignored;
        }
        slid = w;
        file = w.files[offset];
      }
      // The caller's [mediaKey] is the row it DISPLAYED; the index is only a
      // position in a stream that can shift between the resolve that produced
      // that row and this one (a membership write moves every later index by
      // one). Playing the neighbouring track because of that is worse than
      // refusing, so the identity is verified before the queue moves.
      if (backgroundMediaKey(file) != mediaKey) {
        _log.w('jumpToOccurrence: row $virtualIndex no longer holds '
            '$mediaKey — refused');
        return BgJumpOutcome.ignored;
      }
      // Armed only once the landing is certain (see [jumpTo]).
      BgTransportHold.instance.raise();
      // ONE set: a sliding jump must never publish the intermediate "new window +
      // OLD index" for a frame (a stream subscriber would read the wrong current
      // file, or a null one when the new window is shorter).
      set(state.copyWith(
        queue: slid?.files ?? state.queue,
        queueWindowStart: slid?.start ?? state.queueWindowStart,
        queueTotal: slid?.total ?? state.queueTotal,
        currentIndex: offset,
        bgAutoPlay: true,
        // Scope verdict belongs to the observer (see [jumpTo]); only the queue
        // hand-back latch is cleared by a deliberate move.
        bgQueueEnded: false,
        // Same as [jumpTo]: an explicit row pick re-activates the terminal run.
        bgExhausted: false,
        bgStepSeq: state.bgStepSeq + 1,
        bgUserAlignSeq:
            userInitiated ? state.bgUserAlignSeq + 1 : state.bgUserAlignSeq,
        userBgSwitchSeq:
            userInitiated ? state.userBgSwitchSeq + 1 : state.userBgSwitchSeq,
        userBgSwitchIndex: userInitiated ? offset : state.userBgSwitchIndex,
      ));
      await _persistCurrentOccurrence();
      return BgJumpOutcome.jumped;
    });
  }

  /// Tiled entrance: selects the queue entry for a VM segment and queues a
  /// one-shot offset seek the scope lands once that file has opened (same
  /// shape as [requestLockTarget], but owned by the wholeVirtual tiled plan
  /// so the two never share a sequence). System-only: never raises the
  /// manual-switch signal.
  Future<void> requestTiledTarget({
    required int index,
    required int targetMs,
  }) async {
    if (!state.enabled) return;
    if (index < 0 || index >= state.queue.length) return;
    // Session-only fields — nothing persistent changed, so skip the write.
    // A tiled entrance is a SYSTEM seek: raise the system-seek seq so the
    // runtime observer re-anchors instead of mirroring it back onto the
    // foreground (which would move the video — the skip-episode report).
    set(state.copyWith(
      currentIndex: index,
      tiledTargetIndex: index,
      tiledSeekTargetMs: targetMs < 0 ? 0 : targetMs,
      tiledSeekSeq: state.tiledSeekSeq + 1,
      bgSystemSeekSeq: state.bgSystemSeekSeq + 1,
    ));
    // Same rule as [requestLockTarget]: a tiled entrance moves the queue, so
    // the recorded position must follow it.
    await _persistCurrentOccurrence();
  }

  /// Notes a SYSTEM bg seek (alignment landing, replay) that the position
  /// mirror must swallow: the runtime observer re-anchors its offset on the
  /// next sample instead of driving the foreground. Session-only, no write.
  void noteSystemSeek() {
    if (!state.enabled) return;
    set(state.copyWith(bgSystemSeekSeq: state.bgSystemSeekSeq + 1));
  }

  /// Notes a SYSTEM foreground seek the bg-master mirror issues itself (the
  /// seek/roll that maps the 副音 timeline onto the video). The position mirror
  /// must swallow its landing instead of reading it as a user fg seek and
  /// rolling the bg queue back — the fg↔bg ping-pong. Symmetric to
  /// [noteSystemSeek]; session-only, no write.
  void noteFgSystemSeek() {
    if (!state.enabled) return;
    set(state.copyWith(fgSystemSeekSeq: state.fgSystemSeekSeq + 1));
  }

  /// Explicit "use bg for the current foreground": clears the old queue
  /// progress (back to the head), drops mapping leftovers and bumps [bgRunSeq]
  /// so the runtime observer restarts its per-run alignment chain (re-align).
  /// Session-only queue fields — the persisted prefs are untouched, so skip
  /// the write (same rule as [step]).
  ///
  /// The landing goes through [BackgroundQueueLogic.pickStartIndex] like every
  /// other queue entry point: the queue deliberately keeps the foreground's own
  /// file, so a blind `currentIndex: 0` ran that file on two engines when the
  /// pool head WAS the foreground.
  void restartForCurrent() {
    if (!state.enabled) return;
    set(_restartPairForNewFg(state).copyWith(
      currentIndex: state.queue.isEmpty
          ? -1
          : BackgroundQueueLogic.pickStartIndex(
              queue: state.queue,
              excludedKey: excludedForegroundKey(),
            ),
    ));
    unawaited(_persistCurrentOccurrence());
  }

  /// Publishes the file-local bg seek WINDOW (仅当前 + 高同步 only; null =
  /// free). Written by the runtime observer every sample — session-only, no
  /// write; the shared-controls adapter clamps to it. The floor is the bg
  /// position mapped to fg 00:00; the ceiling the one mapped to fg 100%.
  void publishSeekWindow({int? floorLocalMs, int? ceilingLocalMs}) {
    if (state.bgSeekFloorLocalMs == floorLocalMs &&
        state.bgSeekCeilingLocalMs == ceilingLocalMs) {
      return;
    }
    set(state.copyWith(
      bgSeekFloorLocalMs: floorLocalMs,
      bgSeekCeilingLocalMs: ceilingLocalMs,
    ));
  }

  /// Sets the session alignment mode (see [BgAlignMode]). With [rerun] the
  /// per-run alignment chain restarts via [bgRunSeq], so the runtime observer
  /// re-applies the mapping immediately; pass false when the caller already
  /// applied the seek itself. Session-only: no persistence write (the
  /// "remember" preference is [alignDefault]/[alignPercent], set by the
  /// dialog's own toggle).
  void setAlignMode({
    required BgAlignMode mode,
    int? percent,
    bool rerun = true,
  }) {
    if (!state.enabled) return;
    set(state.copyWith(
      alignMode: mode,
      alignPercent: (percent ?? state.alignPercent).clamp(0, 100),
      bgRunSeq: rerun ? state.bgRunSeq + 1 : state.bgRunSeq,
    ));
  }

  /// Records the AUTHORITATIVE lock offset (`fgAnchor - bgAnchor`, ms) of a user
  /// alignment. The runtime observer then treats it as the pair's fixed offset
  /// and stops re-deriving one from position samples, so the user's alignment
  /// outranks the linkage level (see [BackgroundPlaybackState.alignOffsetMs]).
  /// Session-only, no write.
  ///
  /// The value is FILE-LOCAL (the aligned file's axis). Bumping
  /// [BackgroundPlaybackState.alignOffsetSeq] asks the runtime observer to
  /// re-pin its queue-VIRTUAL counterpart ([setAlignVirtualOffset]) — even when
  /// the numeric value repeats.
  void setAlignOffset(int? offsetMs) {
    if (!state.enabled) return;
    set(state.copyWith(
      alignOffsetMs: offsetMs,
      alignOffsetSeq: state.alignOffsetSeq + 1,
      // A null offset tears the whole alignment down; a fresh one KEEPS the
      // previous pin (and the file it was pinned on) until the runtime
      // re-derives it, so the mirror never loses its `offsetReady` for a frame.
      alignVirtualOffsetMs:
          offsetMs == null ? null : state.alignVirtualOffsetMs,
      alignOffsetAnchorIndex:
          offsetMs == null ? null : state.alignOffsetAnchorIndex,
      alignOffsetAnchorKey: offsetMs == null ? null : state.alignOffsetAnchorKey,
    ));
  }

  /// Records the runtime observer's queue-VIRTUAL conversion of
  /// [alignOffsetMs], the queue index it was derived on and the aligned FILE's
  /// media key (see [BackgroundPlaybackState.alignVirtualOffsetMs] /
  /// [BackgroundPlaybackState.alignOffsetAnchorKey]). Session-only, no write.
  void setAlignVirtualOffset({
    required int? offsetMs,
    required int? anchorIndex,
    required String? anchorKey,
  }) {
    if (state.alignVirtualOffsetMs == offsetMs &&
        state.alignOffsetAnchorIndex == anchorIndex &&
        state.alignOffsetAnchorKey == anchorKey) {
      return;
    }
    set(state.copyWith(
      alignVirtualOffsetMs: offsetMs,
      alignOffsetAnchorIndex: anchorIndex,
      alignOffsetAnchorKey: anchorKey,
    ));
  }

  /// Requests a cross-file CONTINUATION under [BgExhaustedAction.nextBg]: the
  /// runtime observer locates the LOOPING 副音 timeline at the current
  /// foreground position and continues there, preserving [alignOffsetMs]. Set
  /// [fromAlign] when the request came from an alignment whose mapped position
  /// fell outside the current file (the「对齐后当前 fg 位置没有 bg」case), which
  /// makes the explanation dialog add its「if it had played naturally…」frame.
  /// Session-only, no write.
  void requestBgContinuation({required bool fromAlign}) {
    if (!state.enabled) return;
    set(state.copyWith(
      bgContinuationSeq: state.bgContinuationSeq + 1,
      bgContinuationFromAlign: fromAlign,
    ));
  }

  /// The scope landed the tiled offset seek: clear the one-shot without
  /// touching the queue position.
  void consumeTiledSeek() {
    if (state.tiledSeekSeq <= 0) return;
    set(state.copyWith(tiledSeekSeq: 0, tiledTargetIndex: -1));
  }

  /// The VM link consumed the manual-switch signal (asked or deliberately
  /// skipped): clear it without touching the queue position.
  void consumeUserBgSwitch() {
    if (state.userBgSwitchSeq <= 0) return;
    set(state.copyWith(userBgSwitchSeq: 0, userBgSwitchIndex: -1));
  }

  Future<void> cycleBgRepeat() async {
    final next = switch (state.bgRepeat) {
      Repeat.none => Repeat.all,
      Repeat.all => Repeat.one,
      Repeat.one => Repeat.none,
    };
    set(state.copyWith(bgRepeat: next));
    await save(state);
    // The background SCENARIO owns repeat (per entry).
    final scenarioId = await _bgScenarioId();
    if (scenarioId != null) {
      try {
        await usePlaybackScenarioStore().setRepeatFor(scenarioId, next);
      } catch (_) {}
    }
  }

  /// Toggles in-list shuffle, anchoring the current file across the reorder so
  /// the jump never surprises the user.
  ///
  /// The order IS the 副音 scenario's own (`order` + `ScenarioState.shuffleSeed`,
  /// ADR 0033): the store mirrors it for synchronous reads but never owns it.
  /// Turning shuffle OFF keeps the seed on the scenario (it is ignored while
  /// sequential) so the one-time adoption in [_syncPrefsFromScenario] cannot
  /// re-enable it.
  Future<void> toggleShuffle() async {
    final on = !state.shuffle;
    final seed = on
        ? DateTime.now().millisecondsSinceEpoch & 0x7fffffff
        : state.shuffleSeed;
    set(state.copyWith(shuffle: on, shuffleSeed: seed));
    // An explicit choice retires the one-time adoption for good: from here on
    // the scenario row is the only authority, even if it looks "unadopted".
    try {
      await _writeAux(kBgShuffleAdoptedMarker, 'true');
    } catch (_) {}
    final scenarioId = await _bgScenarioId();
    if (scenarioId != null) {
      try {
        await usePlaybackScenarioStore().setOrderFor(
          scenarioId,
          on ? PlaybackOrder.shuffled : PlaybackOrder.sequential,
          shuffleSeed: on ? seed : null,
        );
      } catch (_) {}
    }
    // The order changed, so the window's global offsets are invalidated:
    // re-resolve it while keeping the file that is playing current.
    await _reloadWindowKeepingCurrent();
    await save(state);
  }

  /// The shared queue surface changed the addressed 副音 scenario's order /
  /// definition. Refresh the cached repeat/shuffle mirror from the scenario row
  /// and re-resolve the runtime window in the NEW order around the playing file
  /// (its numeric offsets are only meaningful in the order they were read in).
  Future<void> onSurfaceOrderChanged(String scenarioId) async {
    // The shared menu wrote the scenario row directly: that is an explicit
    // choice, so the legacy adoption must not infer over it.
    await _syncPrefsFromScenario(scenarioId, adoptLegacyShuffle: false);
    if (state.enabled && DbModule.isReady) {
      await _reloadWindowKeepingCurrent();
      await save(state);
    }
  }

  /// Re-resolves the queue window from the pool, keeping the file that is
  /// playing current. Used after a scenario-order change (shuffle toggle), where
  /// the window's global offsets are invalidated.
  ///
  /// Runs through [_serializedMove]: it reads the current file, awaits the pool
  /// page and writes `currentIndex`, so a step/jump landing inside that await
  /// would otherwise be overwritten by the pre-move anchor (an audible rewind).
  Future<void> _reloadWindowKeepingCurrent() => _serializedMove(() async {
        if (!state.enabled || !DbModule.isReady) return;
        final cur = currentFile;
        try {
          // Centre the page on the file that is playing: the order changed, the
          // playing item did not. The anchor is the media KEY, never the numeric
          // index — the index was taken in the OLD order (the whole reason this
          // reload exists), so centring on it pointed the page at unrelated
          // content and dropped the playing file onto the page head.
          final w = await BackgroundScenarioPool.shared.window(
            aroundFile: cur,
          );
          if (w.files.isEmpty) return;
          final index = BackgroundQueueLogic.pickStartIndex(
            queue: w.files,
            preferredKeys: [
              if (cur != null) backgroundMediaKey(cur),
              if (w.focusKey != null) w.focusKey!,
            ],
            excludedKey: excludedForegroundKey(),
          );
          set(state.copyWith(
            queue: w.files,
            queueWindowStart: w.start,
            queueTotal: w.total,
            currentIndex: index,
          ));
        } catch (_) {}
      });

  // ── Queue refresh (candidate sources may change while playing) ──

  /// Replaces the queue from a fresh candidate resolve. When the current file
  /// still exists (by media key) it stays current and keeps playing.
  ///
  /// When the current file has LEFT the pool, playback is PAUSED and the queue
  /// lands on the new head instead of silently switching tracks: the pool is
  /// the user's list of what 副音 may play, and removing the playing entry does
  /// not mean "play the next one now". The user presses play (or picks a row)
  /// to continue; nothing audible changes underneath them.
  Future<void> replaceQueue(
    List<FileItem> candidates, {
    BgQueueWindow? window,
    bool? autoplayOverride,
  }) async {
    if (!state.enabled) {
      _log.w('replaceQueue: not enabled — ignored');
      return;
    }
    if (candidates.isEmpty) {
      // A source refresh that finds nothing must not silently kill the whole
      // subsystem (and its queue); keep what is playing and let the caller
      // report "no candidates".
      _log.w('replaceQueue: empty candidate list — keeping the current queue');
      return;
    }
    // Like [enableWithQueue]: a WINDOW over the scenario stream, already in the
    // scenario's order; a caller-supplied list is a window at the head.
    final w = window ?? BgQueueWindow.ofList(List<FileItem>.of(candidates));
    final ordered = w.files;
    if (ordered.isEmpty) return;
    final cur = currentFile;
    final curKey = cur == null ? null : backgroundMediaKey(cur);
    final bool currentLeftPool = curKey != null &&
        !ordered.any((f) => backgroundMediaKey(f) == curKey);
    // Keep playing what was playing; the remembered position (the window's
    // focus) is only a fallback, and BOTH go through the same-file guard. The
    // pool's window is centred on the playing item when the caller knows it
    // (`window(around:)`), so the two agree unless the file left the pool.
    final index = BackgroundQueueLogic.pickStartIndex(
      queue: ordered,
      preferredKeys: [
        if (curKey != null) curKey,
        if (w.focusKey != null) w.focusKey!,
      ],
      excludedKey: excludedForegroundKey(),
    );
    set(state.copyWith(
      queue: ordered,
      queueWindowStart: w.start,
      queueTotal: w.total,
      currentIndex: index,
      // The playing file left the pool: stop instead of switching to the head.
      // An explicit [autoplayOverride] wins: the caller already decided the
      // transport for the entry it is feeding.
      bgAutoPlay: autoplayOverride ?? (currentLeftPool ? false : state.bgAutoPlay),
    ));
    if (currentLeftPool) {
      _log.i('replaceQueue: the playing file left the pool — paused at the '
          'new head instead of switching');
    }
    await save(state);
    await _persistCurrentOccurrence();
  }

  /// How a live run folds a tag-membership change into its queue
  /// (`bg.queueSyncMode`).
  Future<void> setQueueSyncMode(BgQueueSyncMode value) async {
    if (state.queueSyncMode == value) return;
    set(state.copyWith(queueSyncMode: value));
    await _writeAux(_kAuxQueueSyncMode, value.name);
  }

  FileItem? get currentFile {
    final s = state;
    if (!s.enabled) return null;
    if (s.currentIndex < 0 || s.currentIndex >= s.queue.length) return null;
    return s.queue[s.currentIndex];
  }

  // ── Persistence ──

  /// AUX-row field names of the `bg.` domain (see [MetaSettingsModule.kBgRowPrefix]).
  static const String _kAuxKeepWarm = 'keepWarm';
  static const String _kAuxStartArmed = 'startArmed';
  static const String _kAuxGateStopBehavior = 'gateStopBehavior';
  static const String _kAuxReactivateMode = 'reactivateMode';
  static const String _kAuxAlignDefault = 'alignDefault';
  static const String _kAuxAlignPercent = 'alignPercent';
  static const String _kAuxApplyScope = 'applyScope';
  static const String _kAuxScopePersist = 'scopePersist';
  static const String _kAuxRatioEnabled = 'ratioEnabled';
  static const String _kAuxRatioExplicit = 'ratioExplicitSave';
  static const String _kAuxRatioScope = 'ratioScope';
  static const String _kAuxAutoFocus = 'autoFocusControl';
  static const String _kAuxSeekLink = 'seekLink';
  static const String _kAuxLockLevel = 'lockLevel';
  static const String _kAuxStepMode = 'stepMode';
  static const String _kAuxAlignAutoPauseSec = 'alignAutoPauseRemainSec';
  static const String _kAuxExhaustedAction = 'exhaustedAction';

  /// How a live run folds a tag-membership change into its running queue.
  static const String _kAuxQueueSyncMode = 'queueSyncMode';
  static const String _kAuxMinSegmentSpanMs = 'minSegmentSpanMs';
  static const String _kAuxPAlignKeepMaxLength = 'pAlignKeepMaxLength';
  static const String _kAuxStickyConsume = 'stickyConsume';
  static const String _kAuxFgWindowZoom = 'fgWindowZoom';
  static const String _kAuxFgWindowPushBg = 'fgWindowPushBg';
  static const String _kAuxSnapEnabled = 'snapEnabled';
  static const String _kAuxSnapReleaseLimit = 'snapReleaseLimit';

  /// 自动使用已保存的映射 (E 节 playback switch).
  static const String _kAuxUseSavedMapping = 'useSavedMapping';

  /// Old single-value 进度锁定 row, read once for migration then ignored.
  static const String _kAuxProgressLockLegacy = 'progressLock';
  static const String _kAuxItemSwitch = 'itemSwitch';
  static const String _kAuxSegmentSwitch = 'segmentSwitch';

  /// Old single-value 跨视频 rule, read once for migration then ignored.
  static const String _kAuxVmAlignRuleLegacy = 'vmAlignRule';
  static const String _kAuxVmScopeMode = 'vmScopeMode';
  static const String _kAuxQuickBar = 'quickBar';
  static const String _kAuxQuickBarAlign = 'quickBarAlign';
  static const String _kAuxRatioItemPrefix = 'ratioItem.';

  /// `dialring.` row holding the side-type align dial ring assignment.
  static const String _kAuxAlignRing = 'alignRingAssignment';

  @override
  Future<BackgroundPlaybackState?> load() async {
    // No catch here: PersistentStore treats a thrown load as FAILED and then
    // gates every write (including the save on dispose) on that. Swallowing
    // the error and returning null looked like a successful empty load, so a
    // transient read/decode error at startup rewrote the persisted blob with
    // defaults at exit.
    final raw = await getKvStore().read(key: _key);
    final decoded = raw == null
        ? const BackgroundPlaybackState()
        : BackgroundPlaybackState.fromJson(json.decode(raw));
    // Shared prefs first, then this window's own queue/cursor on top.
    final withPosition = await _mergeSessionPosition(decoded);
    final merged = await _mergeAuxRows(withPosition);
    return normalizeLoaded(merged);
  }

  /// Merges the `bg.*` AUX rows over the KV snapshot.
  ///
  /// The rows are the only persistence route for the fields they back (they
  /// are JsonKey-excluded from the KV JSON), so an absent row simply keeps the
  /// code default — never an error.
  static Future<BackgroundPlaybackState> _mergeAuxRows(
    BackgroundPlaybackState base,
  ) async {
    if (!MetaSettingsModule.ready) return base;
    final rows = await MetaSettingsModule.loadBgRows();
    final dialRows = await MetaSettingsModule.loadDialRingRows();
    if (rows.isEmpty && dialRows.isEmpty) return base;

    final perMedia = <String, MediaRatio>{};
    for (final e in rows.entries) {
      final key = e.key;
      if (key.startsWith(_kAuxRatioItemPrefix)) {
        final mediaKey = key.substring(_kAuxRatioItemPrefix.length);
        final json = ValueCodec.decodeJson(e.value);
        if (mediaKey.isEmpty || json is! Map) continue;
        try {
          perMedia[mediaKey] = MediaRatio.fromJson(
            {for (final k in json.keys) '$k': json[k]},
          );
        } catch (err) {
          _log.w('bg.ratioItem<$mediaKey> malformed: $err');
        }
      }
    }

    // 进度锁定 split: prefer the new two-axis rows; otherwise map the legacy
    // single value once (full → linked+high, playPauseOnly → linked+low,
    // independent → independent with the level default kept).
    var seekLink = BgSeekLink.values.asNameMap()[rows[_kAuxSeekLink]];
    var lockLevel = BgLockLevel.values.asNameMap()[rows[_kAuxLockLevel]];
    if (seekLink == null && lockLevel == null) {
      final migrated = migrateLegacyProgressLock(rows[_kAuxProgressLockLegacy]);
      if (migrated != null) {
        seekLink = migrated.link;
        lockLevel = migrated.level;
      }
    }

    // 跨视频 split: the legacy single value mapped both transitions at once, so
    // an explicit legacy row is expanded into the two switches.
    var itemSwitch = BgCrossAction.values.asNameMap()[rows[_kAuxItemSwitch]];
    var segmentSwitch =
        BgCrossAction.values.asNameMap()[rows[_kAuxSegmentSwitch]];
    if (itemSwitch == null && segmentSwitch == null) {
      switch (rows[_kAuxVmAlignRuleLegacy]) {
        case 'perSegment':
          itemSwitch = BgCrossAction.newBg;
          segmentSwitch = BgCrossAction.newBg;
        case 'tiled':
          itemSwitch = BgCrossAction.newBg;
          segmentSwitch = BgCrossAction.keepPlaying;
      }
    }

    // One-time resource reset (E): installs that predate the on-demand
    // defaults may hold keepWarm/startArmed ON. While the marker is absent the
    // stored rows are ignored, so nothing 副音-related runs at launch. No write
    // here: load() runs while the settings module is still settling, and an
    // AUX write from inside it deadlocked startup. The setters write the
    // marker, so a later deliberate opt-in survives.
    final resourceFlags = bgResourceFlagsAfterReset(
      markerPresent: rows[kBgResourceDefaultsMarker] != null,
      keepWarm: ValueCodec.decodeBool(
        rows[_kAuxKeepWarm],
        fallback: base.keepWarmPlayer,
      ),
      startArmed: ValueCodec.decodeBool(
        rows[_kAuxStartArmed],
        fallback: base.startArmed,
      ),
    );

    return base.copyWith(
      seekLink: seekLink ?? base.seekLink,
      lockLevel: lockLevel ?? base.lockLevel,
      stepMode:
          BgStepMode.values.asNameMap()[rows[_kAuxStepMode]] ?? base.stepMode,
      alignAutoPauseRemainSec: clampAlignWarnRemainSec(
        ValueCodec.decodeInt(
          rows[_kAuxAlignAutoPauseSec],
          fallback: base.alignAutoPauseRemainSec,
        ),
      ),
      bgExhaustedAction:
          BgExhaustedAction.values.asNameMap()[rows[_kAuxExhaustedAction]] ??
              base.bgExhaustedAction,
      queueSyncMode:
          BgQueueSyncMode.values.asNameMap()[rows[_kAuxQueueSyncMode]] ??
              base.queueSyncMode,
      minSegmentSpanMs: ValueCodec.decodeInt(
        rows[_kAuxMinSegmentSpanMs],
        fallback: base.minSegmentSpanMs,
      ).clamp(kMinMinSegmentSpanMs, kMaxMinSegmentSpanMs),
      pAlignKeepMaxLength: ValueCodec.decodeBool(
        rows[_kAuxPAlignKeepMaxLength],
        fallback: base.pAlignKeepMaxLength,
      ),
      stickyConsume:
          BgStickyConsume.values.asNameMap()[rows[_kAuxStickyConsume]] ??
              base.stickyConsume,
      fgWindowZoom: ValueCodec.decodeDouble(
        rows[_kAuxFgWindowZoom],
        fallback: base.fgWindowZoom,
      ).clamp(FgDisplayWindowMath.kMinZoom, FgDisplayWindowMath.kMaxZoom),
      fgWindowPushBg: ValueCodec.decodeBool(
        rows[_kAuxFgWindowPushBg],
        fallback: base.fgWindowPushBg,
      ),
      snapEnabled: ValueCodec.decodeBool(
        rows[_kAuxSnapEnabled],
        fallback: base.snapEnabled,
      ),
      snapReleaseLimit: ValueCodec.decodeInt(
        rows[_kAuxSnapReleaseLimit],
        fallback: base.snapReleaseLimit,
      ).clamp(SegmentSnap.kMinReleaseLimit, SegmentSnap.kMaxReleaseLimit),
      alignRingAssignment:
          AlignRingAssignment.values.asNameMap()[dialRows[_kAuxAlignRing]] ??
              base.alignRingAssignment,
      keepWarmPlayer: resourceFlags.keepWarm,
      startArmed: resourceFlags.startArmed,
      gateStopBehavior:
          BgGateStopBehavior.values.asNameMap()[rows[_kAuxGateStopBehavior]] ??
              base.gateStopBehavior,
      bgReactivateMode:
          BgReactivateMode.values.asNameMap()[rows[_kAuxReactivateMode]] ??
              base.bgReactivateMode,
      mappingEnabled: ValueCodec.decodeBool(
        rows[_kAuxUseSavedMapping],
        fallback: base.mappingEnabled,
      ),
      alignDefault:
          bgAlignDefaultFromName(rows[_kAuxAlignDefault]) ?? base.alignDefault,
      alignPercent: ValueCodec.decodeInt(
        rows[_kAuxAlignPercent],
        fallback: base.alignPercent,
      ).clamp(0, 100),
      applyScope: BgApplyScope.values.asNameMap()[rows[_kAuxApplyScope]] ??
          base.applyScope,
      scopePersist: ValueCodec.decodeBool(
        rows[_kAuxScopePersist],
        fallback: base.scopePersist,
      ),
      volumeRatioEnabled: ValueCodec.decodeBool(
        rows[_kAuxRatioEnabled],
        fallback: base.volumeRatioEnabled,
      ),
      ratioExplicitSave: ValueCodec.decodeBool(
        rows[_kAuxRatioExplicit],
        fallback: base.ratioExplicitSave,
      ),
      ratioScope: RatioScope.values.asNameMap()[rows[_kAuxRatioScope]] ??
          base.ratioScope,
      autoFocusControl: ValueCodec.decodeBool(
        rows[_kAuxAutoFocus],
        fallback: base.autoFocusControl,
      ),
      // 跨视频拆分成两个独立开关: prefer the new rows; otherwise map the legacy
      // single value once (perSegment → both newBg; tiled → item newBg +
      // segment keepPlaying). An absent legacy row keeps the code defaults.
      bgItemSwitch: itemSwitch ?? base.bgItemSwitch,
      bgSegmentSwitch: segmentSwitch ?? base.bgSegmentSwitch,
      bgVmScopeMode: BgVmScopeMode.values.asNameMap()[rows[_kAuxVmScopeMode]] ??
          base.bgVmScopeMode,
      quickBarEnabled: ValueCodec.decodeBool(
        rows[_kAuxQuickBar],
        fallback: base.quickBarEnabled,
      ),
      quickBarAlign:
          BgQuickBarAlign.values.asNameMap()[rows[_kAuxQuickBarAlign]] ??
              base.quickBarAlign,
      perMediaRatio: perMedia.isEmpty ? base.perMediaRatio : perMedia,
    );
  }

  static Future<void> _writeAux(String field, String? encoded) async {
    if (encoded == null) return;
    await MetaSettingsModule.saveBgRow(field, encoded);
  }

  @override
  Future<void> save(BackgroundPlaybackState s) async {
    // WHERE this window is belongs to it alone; the shared blob keeps only the
    // preferences (volume ratios, apply scope, rate, shuffle-on, repeat, …).
    await _persistPosition(s);
    if (!AppInstance.isPrimary) return;
    try {
      final json = s.toJson();
      for (final field in _positionFields) {
        json.remove(field);
      }
      await getKvStore().write(key: _key, value: jsonEncode(json));
    } catch (e) {
      _log.e('Error saving BackgroundPlaybackState: $e');
    }
  }

  /// Removes an AUX row (empty-value tombstone). Used when a per-media ratio
  /// override is cleared so the media falls back to the global pair.
  static Future<void> _deleteAux(String field) =>
      MetaSettingsModule.saveBgRow(field, '');

  static BackgroundPlaybackState normalizeLoaded(BackgroundPlaybackState s) {
    // Loaded JSON never carries session fields; make that explicit and clamp
    // persisted prefs into sane ranges.
    final fg = s.fgVolumePercent.clamp(0, 100);
    final bg = s.bgVolumePercent.clamp(0, 100);
    final rate = s.rate <= 0 ? 1.0 : s.rate;
    return s.copyWith(
      // 开机状态: a cold launch arms the run (engine built) but never plays —
      // the gate stays CLOSED, so no scope/映射 auto-start may fire until the
      // user opens it from the quick bar. With startArmed off the subsystem
      // stays fully off.
      enabled: s.startArmed,
      gateOpen: false,
      controlTarget: ControlTarget.foreground,
      currentIndex: -1,
      bgAutoPlay: false,
      fgVolumePercent: fg,
      bgVolumePercent: bg,
      rate: rate,
      bgPipSizePercent:
          s.bgPipSizePercent.clamp(kMinBgPipSizePercent, kMaxBgPipSizePercent),
      bgSplitPrimaryPercent: s.bgSplitPrimaryPercent
          .clamp(kMinBgSplitPrimaryPercent, kMaxBgSplitPrimaryPercent),
      // Shuffle is on by default. A snapshot without a local seed (a legacy
      // one, whose order used to live in the shared tag view; or a fresh
      // install) gets a RANDOM one, which is what "a random first 副音 play"
      // means once the permutation is background-local.
      shuffleSeed: s.shuffle
          ? (s.shuffleSeed == 0
              ? (Random().nextInt(0x7ffffffe) + 1)
              : s.shuffleSeed)
          : 0,
      // Session-only state always starts clean.
      displayTarget: ControlTarget.foreground,
      openQuickPanel: BgQuickPanel.none,
      bgExhausted: false,
      bgOutOfScope: false,
      bgQueueEnded: false,
      vmScopeKeyOverride: null,
      vmSessionActive: false,
      vmAlignResetSeq: 0,
      vmTiledOverrides: const <String, VmTiledSlot>{},
      vmTiledSeq: 0,
      tiledSeekSeq: 0,
      tiledSeekTargetMs: -1,
      tiledTargetIndex: -1,
      userBgSwitchSeq: 0,
      userBgSwitchIndex: -1,
      bgUserAlignSeq: 0,
      alignOffsetMs: null,
      alignVirtualOffsetMs: null,
      alignOffsetAnchorIndex: null,
      alignOffsetAnchorKey: null,
      alignOffsetSeq: 0,
      // The 作用范围 preference survives only when the user asked it to.
      applyScope: s.scopePersist ? s.applyScope : BgApplyScope.currentOnly,
      scopeAnchorKey: null,
      bgOffMediaKeys: const <String>{},
      segmentEditMode: false,
      segmentEditDraft: null,
      segmentEditStageOnly: false,
      // 时长探测 is per-session: the queue's durations are re-resolved (and
      // re-probed) on the next run.
      bgDurationFailedKeys: const <String>{},
      bgDurationUnknownKeys: const <String>{},
      bgDurationProbing: false,
      bgDurationProbeSeq: 0,
    );
  }
}

BackgroundPlaybackStore useBackgroundPlaybackStore() =>
    create(() => BackgroundPlaybackStore());
