# Background playback - tasks

## Open

- [x] Retired `bg_src_*` ARB keys: DELETED (the one live key became
      `bg_source_refresh_idle_body`); git history keeps them for rollback.
- [x] pip/split layouts: implemented (ADR 0035) - pip anchor/size, split
      axis/primary share, LAY rules, settings rows gated on the layout.
- [x] Replace the file-level `F:` tokens (ENG, GATE-7, LOCK-7) with literal
      test names.

## Next - unify 副音 as a second scenario instance

Direction (decided 2026-12-10): bg and fg are BOTH scenario play. The bg
workspace stops being "a state container over the reserved tag view" and
becomes a real scenario with sources; the queue panel becomes one shell over
two data sets. Keep the bg engine on real single files (`withVmOverlay: false`,
VM-2 unchanged) - same mechanism, no display-layer merge.

Locked decisions:

- Default bg sources: the reserved 「副音备选」 tag (`tagMembers`) + a
  SOURCE-LEVEL mirror of the fg scenario's sources. "Copy fg" resolves on the
  bg side; it does not read the fg's tag view. Default = both.
- No user-defined bg sources this round.
- Source sync: keep the tag row, delete the other rows, re-add the fg mirror.
  No new column, no schema bump, no migration.
- Legacy queue mode has no fg sources: degrade to the tag source only.
- Manual track switch anchors 副音 00:00 at the current fg moment; the first
  activation keeps the automatic duration rule; natural completion keeps the
  offset (POOL-9, ADR 0024).

### A. Give the bg workspace sources

- [x] New service `background_scenario_sources.dart`: ensure the reserved tag
      source exists, mirror the fg workspace's source rows (`currentPlaybackWorkspace`),
      write only on change.
- [x] Call it from `ensureBackgroundPlaybackWorkspace()` after the workspace resolves.
- [x] Cover: fresh workspace, entry workspace, legacy mode, deleted reserved tag,
      fg with zero sources (mirror must not wipe the tag row).
- [x] ADR superseding the `ScenarioKind.background` "CONTENT is not a scenario
      source" contract (`scenario_kind.dart:20-30`); update 0002's status text.
- [x] `rules.md` row for the default source set.

### B. Resolve the bg queue through the scenario

- [x] `BackgroundScenarioPool.window/windowAt` -> `resolvePageFor` bounded pages;
      the playing file is located by identity (`resolveItemByOccurrenceFor`),
      with the bg workspace state's `currentVirtualPos` as the fallback anchor.
- [x] Retire `resolveBackgroundCandidates` and the local Fisher-Yates
      permutation. `BgPoolRevision` stays: the reserved tag is still a SOURCE,
      so its coalesced membership burst is still a real input (the observer now
      folds it together with the scenario revision).
- [x] `BgQueueSyncObserver` reacts to the bg scenario's own queue revision
      (`sourceScanRevision` / `notifyQueueRefetch`) as well as the tag burst.
- [x] Queue panel: the shared `ScenarioBrowser(target: background)` now mounts
      the foreground `PagedScenarioMediaDataSource`; the bg-specific fork
      (`PagedBackgroundMediaDataSource`) is deleted (F3c).
- [x] Keep the duration probe, mapped-row highlight and `jumpToOccurrence` guards
      on the unified surface.

### C. A second playback provider (the hard part)

Goal: fg and bg run the SAME provider over two scenario ids, with two position
signals and two feed sinks. Staged so every step ends green.

#### C1 - Provider seams (no behavior change) [DONE]

- [x] `ScenarioPlaybackProvider`: add
      `ScenarioPlaybackProvider({PlaybackScenarioStore? store, String? Function()? scenarioId, PlaybackFeed? feed, PlaybackPositionSignal? position, bool vmSessions = true})`.
      `scenarioId` defaults to the store's active scenario; every
      `_store.state.activeScenarioId` read goes through `_scenarioId`.
- [x] New `PlaybackFeed` (`playback/playback_feed.dart`):
      `Future<void> feed(PlaybackEntry entry)` and `Future<void> autoplay()`.
      `QueuePlaybackFeed` is today's `usePlayQueueStore().update(...)` +
      `useAppStore().updateAutoPlay(true)`.
- [x] `PlaybackPositionSignal`: the provider takes the signal in its
      constructor (default `.instance`); the class now has a public constructor
      so the bg context can own its own. The FG consumers (`player.dart`,
      `neighbor_window_request.dart`) keep the singleton.
- [x] `_startVmSession` returns false immediately when `vmSessions == false`
      (bg never opens a VM session: VM-2).
- [x] Red first: `test/scenario_playback_provider_context_test.dart` (4 cases).
- [x] Existing provider tests stay green: `playback_scenario_test.dart`, the
      VM tap tests, `scenario_position_external_feed_test.dart` (122 cases).
- [x] The scenario-scoped store reads moved to the id-explicit APIs
      (`currentItemFor`, `setCurrentItemFor`, `getState`, `resolvePageFor`,
      `resolveItemAtIndexFor`, `indexedTotalCountFor`); the active-bound
      methods now delegate to the id-explicit ones, so the default provider
      behaves exactly as before.

#### C2 - Registry instances [DONE]

- [x] `PlaybackProviderRegistry`: keeps the static API, holds `_fgProvider` and
      `_bgProvider`. `scenario` returns the fg one; `background` is the bg one.
      Bg is constructed with
      `scenarioId: () => currentBackgroundWorkspace(store)?.id`,
      `vmSessions: false`, its own `PlaybackPositionSignal`, and
      `BackgroundPlaybackFeed` (services/background_playback_feed.dart).
- [x] The bg provider NEVER falls back to the active scenario: the `_scenarioId`
      getter treats an explicit callback's null as authoritative (a `??` there
      was a real bug the C2 test caught).
- [x] Same-file guard: `backgroundFeedAllowed` refuses the file the fg is
      currently playing (honoring `allowSameFgBgFile`), mirroring
      `BackgroundQueueLogic.pickStartIndex`'s rule.
- [x] Red first: `test/playback_provider_registry_instances_test.dart` (4
      cases, including the guard).

#### C3 - Feed the bg runtime from the provider (decision point) [DONE, provider/feed shell retired by ADR 0043]

- [x] First (smaller): the bg feed sink calls the existing
      `BackgroundPlaybackStore` entry points (`replaceQueue` + transport), so the
      engine stays owned by `BackgroundPlaybackScope`. This is a bridge, not a
      rewrite. (`BackgroundPlaybackFeed.feed` does the guarded single-row
      `replaceQueue`.)
- [x] Decide and record: **ADR 0027** - the provider is the single writer of
      the 副音 scenario position; the store keeps the synchronous window and
      delegates the write via `ScenarioPositionBookkeeper`
      (`BackgroundPlaybackBootstrap.init` attaches `background.bookCurrent`).
      Pinned by `test/bg_position_bookkeeper_test.dart` and the provider's
      `bookCurrent` case.
- [x] Repeat and shuffle authority: `bgRepeat` is a MIRROR (the cycle command
      writes the scenario once via `setRepeatFor`, then updates the mirror),
      and the shuffle override is never persisted to the scenario (ADR 0026).
- [x] Explicitly avoid both writing: `_persistCurrentOccurrence` keeps the
      delegated path as its only scenario write (the direct write is the
      store-free fallback), and the provider's `next/previous/advanceTo` are the
      only other entry to the same writer.
- [x] Acceptance: bg prev/next/jump costs <= one fg queue page read; the bg
      queue always equals the provider's page; the engine keeps playing across
      a panel close. Closed by `bg_step_cost_test.dart` (POOL-19) and
      `bg_panel_close_test.dart` (POOL-20); the queue/page equality is held by
      POOL-11.

#### C4 - Retire the duplicated authority (per ADR 0027)

- [x] `shuffleSeed` owner: SUPERSEDED by ADR 0033 / POOL-14 - the 副音 shuffle
      is the scenario's `order` + seed, and the store only mirrors it.
- [x] `bgRepeat` derived read: DECIDED to keep the mirror (P7). The scenario is
      authoritative; `cycleBgRepeat` writes it through `setRepeatFor` and then
      updates the mirror for synchronous reads.
- [x] `queue/queueWindowStart/queueTotal/currentIndex` STAY as the runtime's
      synchronous window cache (ADR 0027 rejected removing them); publishing
      the window from the provider remains a possible later pass.
- [x] `build_runner` (Freezed): no field was removed, so nothing to regenerate.

### D. Projection layer (after A-C)

- [x] Pure `BgProjection` (`services/bg_projection.dart`) composing
      `BgQueueTimeline`, `resolveLockTarget`, `resolveBgContinuation`,
      `ActiveMappingResolver` and the repeat mode: one pure `project(...)`
      returning the timeline position, the target (natural or mapped), the
      continuation, the exhausted flag and the tiled rows. No store reads.
- [x] Red first: `test/bg_projection_test.dart` (4 cases, all green).

#### P - Event-level sync and the projection slider (current plan)

The agreed model (ADR 0028): sync happens on EVENTS only; a tick may at most
DETECT a stall and the pair is resynced once. `bgRateLock` only shares the rate.
Consecutive skips may accumulate error - a seek event is a target, not an exact
equality.

- [x] **P1a - event-level sync core**: remove the per-tick drift correction
      (`resolveBgMirrorAction` no longer takes `driftMs`); a settled sample
      returns `none` once the offset is ready (it still anchors the first one);
      `nextStallResync` latches ONE resync per stall (2 s threshold, re-arms
      from a healthy sample); `kContinuousDriftToleranceMs` becomes
      `kStallResyncThresholdMs`. Red first: `test/bg_stall_resync_test.dart`;
      LOCK-4 superseded by LOCK-11; `bg_continuous_sync_test.dart` retired.
- [x] **P1b - cycle-aware landing (Repeat.one)**: the landing honours the bg
      list's own cycle - `all` = whole queue modulo, `one` = the current file
      modulo with `fileIndex` fixed, `none` = one-way clamp; the mapping and the
      projection share the rule; under `one` `resolveBgContinuation` returns null
      (the engine owns the replay) and the seek window publishes null.
      Red tests: `'repeat one loops inside the file on a foreground seek'`,
      `'repeat one never continues to the next file'`,
      `'repeat none clamps and never wraps'`,
      `'a looping pair is not mistaken for a stalled one'`. ADR 0029.
- [x] **P2 - the offset changes only on events**: update the pinned offset on
      alignment / seek landing / file switch / cycle re-anchor only; outside the
      effective range keep the last value in a read-only `projectionOffsetMs`
      (cleared only by an explicit restart `bgRunSeq` or a queue rebuild).
      Red tests: `'leaving the effective range keeps the projection offset'`,
      `'an explicit restart clears the projection offset'`.
- [x] **P3 - split the control target**:
      - Facts (verified): `bgPairInEffect` (state:64) =
        `enabled && gateOpen && !bgOutOfScope && !bgExhausted && !bgQueueEnded`;
        `bgOwnsControls` (71) = `bgPairInEffect && controlTarget == background`;
        `bgOwnsDisplay` (76) = `bgPairInEffect && displayTarget == background`.
      - Predicates (FINAL, from the plan review):
        - `bgUiTarget = enabled && gateOpen && !bgExhausted &&
          controlTarget == background`. Out of 作用范围 and queue-ended do NOT
          drop the UI target - the controls stay usable there, that is the
          point of the split. The stopRestoreFg terminal state keeps handing
          the pair back (GATE-4 stays true).
        - `bgTransportTarget = bgPairInEffect && controlTarget == background`
          (exactly the old `bgOwnsControls`): only an audible pair takes
          play/pause.
        - `bgOwnsDisplay` unchanged.
        - `bgPairInEffect` KEEPS its name: a fake cut is not in the getter
          (every consumer ANDs `!fakeCutActive`), so renaming it `bgAudible`
          would promise more than it delivers.
      - UI consumers -> `bgUiTarget` (verified: 17 sites plus 2 inline copies):
        `control_target_indicator`, `control_bar_slider` (VM marks), circle
        slider, phone ring dial, desktop stacked layout, playlist dock,
        shuffle button, next/previous, legacy bar, play-queue button, more-menu
        shuffle row, `background_playback_menu_button` (inline copy at :72),
        quick bar (inline copy at :163; its gate/stop button stays
        `bgPairInEffect`), PotPlayer OSD text,
        `BackgroundPlaybackRouter.targetIsBackground`, `setAutoFocusControl`'s
        hand-back. Acceptance: a `bgOwnsControls` grep over `lib/` returns
        nothing.
      - Transport consumers -> `bgTransportTarget`: `setActiveTransportFlag`,
        `resolveActivePlayer`, and the executor's direct-play branch
        (`potplayer_key_executor:263`).
      - ONE shared view builder used by BOTH `resolveActivePlayer` and
        `BackgroundTargetMediaScope` (today each builds the engine view itself;
        two copies of the transport rule WILL drift). While `bgUiTarget &&
        !bgTransportTarget` the published view is the FOREGROUND player for
        transport, step, save AND position/seek: a parked engine's clock must
        never stand in for the playing video (P5 swaps position/seek for the
        projection). Rebase EVERY transport field (`play`, `pause`, `isPlaying`,
        `isInitializing`, `backward`, `forward`, `stepBackward`, `stepForward`,
        `exactStepRelativeImpl`, `stepIntentTargetMs`, `saveProgress`), not just
        play/pause - otherwise a frame step or saveProgress still hits a silent
        engine.
      - The slider's bg seek WINDOW applies only while the published view is
        the engine's (`bgTransportTarget`): the window is file-local to the
        engine. VM mark suppression follows `bgUiTarget`.
      - Red tests: a truth table on the getters
        (`test/bg_control_target_split_test.dart`), `'the blue frame follows
        the UI target, not audibility'`, `'a parked engine stays the UI
        target'`, `'a scope miss silences without dropping the target'`, and
        `'a parked pair never starts the engine from the play button'` (the
        existing engine + `Provider<MediaPlayer>` harness of
        `bg_transport_flag_ownership_test.dart`; there is NO `debugPlayer`
        seam). Existing assertions to update: `bg_pair_gate_test` (14
        `bgOwnsControls`), `background_gate_activation_transport_test` (4),
        `bg_pair_scope_mirror_test` (3), `bg_control_bar_step_routing_test`
        (2), `minimal_progress_overlay_bg_target_test` (1).
      - ADR 0030 + an ENG rules row; GATE-4 is SUPERSEDED (its hand-back clause
        now covers the transport and the picture only - append, never edit).
        GATE-9 stays: its transport rule is unchanged, only the wording around
        it moved.
      - `build_runner` is NOT needed (getters only).
      - Landed: `bgAddressable`, `bgUiTarget`, `bgTransportTarget` in the state;
        every consumer migrated (grep clean); routing rows now use
        `bgAddressable`; ENG-6 added, GATE-4 superseded (`83 rule rows`);
        `test/bg_control_target_split_test.dart` (8 cases) plus the frame and
        parked-transport cases in the existing suites.
- [x] **P4 - projection notifier (D2)**: `BgProjectionNotifier` with
      `updateDurations()` (async, result bound to the queue identity - a stale
      resolution is dropped; `useFuture` keeps old data, so this is real) and
      `updatePosition(fgMs)` (synchronous pure math). It consumes the runtime
      observer's existing `durationsFuture` / `BgQueueTimeline`; no new DB read.
      Red tests: `'a queue change re-projects with the resolved durations'`,
      `'stale durations for a previous queue are never published'`,
      `'the projection stands down when a duration is unknown'`.
- [x] **P5 - the slider consumes the projection**:
      - Axis (review decision): the projected slider is the PROJECTED FILE's
        LOCAL axis (the user-confirmed 「理论副音投影时间」), not the queue
        virtual axis. P6 is re-scoped accordingly: file-local boundary ticks +
        mapping bands, no tiled queue rows (those need the virtual axis).
      - `MediaPlayer` (`lib/models/player.dart`) gains narrow copy helpers
        (`withTransportFrom`, `withPosition`) instead of a general `copyWith`
        (final fields, nullable `finishSeek`).
      - The notifier is created in `BackgroundRuntimeScope` and published via a
        dedicated `InheritedWidget` (`BgProjectionScope.maybeOf`) - NOT a
        `Provider<ValueListenable<...>>`: the target scope must read it in a
        build where the runtime scope may be absent, and hook order forbids a
        conditional `useValueListenable`.
      - Feed it from an INDEPENDENT effect at the TOP of the runtime scope: the
        mirror sample effect returns early exactly in the parked states P5
        covers (`bgMirrorStandsDown`, run seq, open key, suppressed, empty
        timeline, unknown virtual, scrubbing), so feeding the projection from
        the sample path would freeze the bar out of 作用范围.
      - `mappings`: `MappingScope` loads them OUTSIDE
        `BackgroundRuntimeScope` (`player_view.dart:60/78` vs `:49`), so it
        publishes them downward through `BgMappingScope`; the runtime feeds
        them to the projection and never re-reads the DB.
      - `offsetMs: projectionOffset.offsetMs ?? effectiveOffset` (the memory
        survives the scope miss - that is why P2 exists).
      - `BackgroundTargetMediaScope`: while `bgUiTarget && !bgTransportTarget`
        and a NATURAL projection exists, publish the projected view - the
        target file's local ms and duration, a `useState` preview for `seek`
        (the class is immutable: without a preview the thumb cannot move), and
        `finishSeek` committing ONE atomic store call that BOTH re-pins the
        offset (otherwise the bar springs back to the pre-drag landing) and
        moves the queue. A mapped or unknown-duration projection stands down
        (the mapped target has no duration and may be another file).
      - The seek window never applies to the projected view: the sliders already
        gate it on `bgTransportTarget` (P3) and the scope's projected view is
        built without floor/ceiling, so the drawn axis and the commit agree.
      - Red tests (`test/bg_projection_slider_test.dart`, the existing engine
        harness): `'the bg slider shows the projection, not the engine
        position'`, `'a projected seek commits through the lock target once'`,
        `'a projected seek re-pins the offset so the bar does not spring
        back'`, `'a mapped span displays but does not retarget the engine'`.
      - ADR 0031 + a LOCK rules row.
      - Landed: `BgProjection.fgMs`, `BgProjectionScope`,
        `requestProjectedSeek` (one atomic pin + lock target), the independent
        feed effect and the slider-local `useBgProjectedSliderView` consumed by
        all three progress surfaces (ADR 0032: the parked projection must not
        replace the shared `MediaPlayer` view). LOCK-13; `85 rule rows`.
- [x] **P6 - the saved mapping bands** (re-scoped by the local-axis decision):
      `computeBgMappingBands` turns every active playMedia segment whose file
      (storage id + canonical path) is the displayed one into fraction spans on
      the track; the linear slider paints them through the existing
      `_CustomTrackShape` (no new row strip). `MappingScope` now loads the
      timeline whenever mapping is enabled (not only while the driver may act)
      and publishes it via `BgMappingScope`. Tiled queue rows and synthetic
      grey rows are dropped with the local-axis decision; the circle slider and
      the phone dial still draw VM marks only (their own painters). MAP-7;
      `F:bg_mapping_bands_test` (5 cases).
- [ ] **P7 - C4 leftovers**: the local shuffle is pinned to the store
      (`'the local shuffle never writes the 副音 scenario'`; it also cycles the
      repeat once so the comparison is provably not vacuous); `bgRepeat` stays a
      scenario mirror. DEFERRED: replacing the system-seek time-window latch
      with an expected-landing match - it touches the most delicate mirror code,
      and every system seek would have to publish its expected landing first.

### Working notes for P (read after compaction)

- The shared slider is `lib/pages/player/control_bar/control_bar_slider.dart`:
  it reads `MediaPlayer` from the nearest provider, so the override point is
  `BackgroundTargetMediaScope`, not the slider.
- `MediaPlayer` is a concrete class with final fields (`lib/models/player.dart`);
  `BackgroundPlaybackEngine.asMediaPlayer(...)` builds the engine view and the
  foreground player is `context.read<MediaPlayer>()` ABOVE the override.
- The engine position is the only synchronous position source in build; queue
  durations are async - do not try to resolve them inside build.
- `requestLockTarget` is
  `Future<void> requestLockTarget({required int index, required int targetMs})`
  on the bg store (~line 1585); it selects the queue entry, queues a one-shot
  seek and persists the occurrence. Commit ONCE on release, never per drag tick.
- `bgOwnsControls` has ~20 lib consumers and many test assertions: the P3
  split must migrate all of them in ONE commit (no alias field).
- `BackgroundRuntimeScope` (`player_view.dart`) is an ancestor of
  `BackgroundTargetMediaScope` (`player.dart`), so a `ValueListenable` provider
  can carry the projection; the first frame after an effect is still null -
  fall back to the engine view.
- `useFuture` keeps the previous data when its future changes
  (`preserveState: true` in flutter_hooks 0.21.3): a duration result MUST be
  checked against the queue it was resolved for.
- P3 transport facts: `setActiveTransportFlag` (`player_control_target_scope`)
  is the play/pause entry; `isBackgroundControlTarget` also gates shuffle and
  stop (`control_bar_slot_actions`) and two keyboard call sites
  (`potplayer_key_executor:263,290`). Only play/pause needs the audible gate -
  the rest never sound.
- Rules sections: the target split is an ENG row; the projected slider is a
  LOCK row. ADR numbers 0030 (split) and 0031 (projected slider) are reserved in
  that order.
- Plan-review facts (verified in code):
  - `bgOwnsControls` has 17 consumer sites in `lib/` plus 2 INLINE copies
    (`background_playback_menu_button.dart:72`, `background_quick_bar.dart:163`);
    the quick bar's gate/stop button must keep `bgPairInEffect`.
  - The seek window is read by THREE sliders (linear, circle, phone ring), not
    just the linear one.
  - `resolveActivePlayer` and `BackgroundTargetMediaScope` each build the
    engine view; the P3 transport rule needs one shared builder.
  - `requestLockTarget` does not move the offset: a projected seek without a
    re-pin springs back (the projection is a pure function of fg position and
    offset).
  - `MappingScope` is OUTSIDE `BackgroundRuntimeScope`, so the projection
    cannot see the loaded mappings in v1.
  - There is no `debugPlayer` seam; widget tests override
    `Provider<MediaPlayer>` and drive a real `BackgroundPlaybackEngine`.
  - `bgExhausted` is set by `markExhausted()` WITHOUT closing the gate or
    clearing `controlTarget` - `bgUiTarget` must exclude it or GATE-4's
    hand-back test breaks.
- Machine note: the full suite has flaked under memory pressure (test-isolate
  load failures, VM/PowerShell OOM, a hang from stale dart processes). Prefer
  `cmd /c "flutter test > build\out.txt 2>&1"` (no PowerShell buffering) and
  kill leftover `dart`/`dartvm` processes from an interrupted run before
  retrying. All flaky files passed individually every time.

### E. Resources [DONE]

- [x] `background_playback_state.dart`: `@Default(false)` for `keepWarmPlayer`
      and `startArmed`; `defaultValue: 'false'` in
      `background_playback_settings_contribution.dart` (existing tests updated
      to the new default).
- [x] One-time AUX reset in `_mergeAuxRows`: when the `bg.resourceDefaultsV2`
      marker is absent, both values are forced false (`bgResourceFlagsAfterReset`).
      Load performs NO write (an AUX write from inside it deadlocked startup);
      the setters write the marker, and each writes BOTH rows so the untouched
      flag's pre-reset row cannot resurrect (ADR 0046). Best effort try/catch;
      the old settings may be discarded.
- [x] `background_playback_scope.dart`: `BgEngineResidency` - once an engine
      was built it is kept for the session
      (`enabled || keepWarm || resident`), and an explicit release
      (`engineReleaseSeq`) drops it (ADR 0047). Session-only.
- [x] Red first: `test/bg_resource_defaults_test.dart` (3 cases).

### F. Second scenario play: full surface parity [DONE]

Direction (decided 2026-12-12 by the product owner): 副音 is a deliberately
RESTRICTED second scenario play - it has every foreground capability, and a
product CLOSED LIST decides what the UI exposes. Not a read-only panel.

- Closed today: VM merge (`virtualMerge`), set-as-active-foreground,
  open-in-new-window, storagedb scenario tab. Everything else (search, sort,
  source edit, excludes, dedupe, rescan, shuffle, repeat, multi-select remove,
  save / load any scenario) is open.
- Source modes: `tagOnly` / `tagAndForeground` (default) / `foregroundOnly` /
  `custom`; sync mode `automatic` (default) / `manual`. Stored on the bg
  scenario row (schema v57, NULL = default). ADR 0033.
- Shuffle is the scenario's (`order` + seed), adopted once from the legacy KV.
- Save As is the normal scenario save: a `userSaved` row, default name prefixed
  with the localized 「副音 」. Loading any scenario into 副音 switches the
  source mode to `custom` after a confirmation.

- [x] F1 surface target: `ScenarioSurfaceTarget`, per-target browser slots,
      `openManagerFromQueue` no longer writes the active scenario for 副音.
      ADR 0017 (scenario_playback); `test/scenario_surface_target_test.dart`.
- [x] F2 schema 57 + source/sync modes + sync gate + shuffle persistence.
      ADR 0033; POOL-12/13/14; `background_scenario_sources_test`,
      `bg_source_mode_gate_test`, `bg_shuffle_persistence_test`,
      `v57_sub_audio_mode_migration_test`.
- [x] F3a/F3b shared queue surface: `ScenarioSurfacePolicy` (closed list) +
      `ScenarioQueueBinding`; `PagedScenarioMediaDataSource` resolves its page,
      current item, follow token, tap transport and VM gate through the binding
      (foreground behaviour unchanged).
- [x] F3c the 副音 mount: `BackgroundQueueBinding`, the dock / queue button now
      render `ScenarioBrowser(target: background)`, and the read-only
      `PagedBackgroundMediaDataSource` fork is deleted.
- [x] F4 open the actions on the 副音 target: id-explicit store actions, sort,
      search, source edit, excludes, dedupe, rescan, shuffle refresh,
      multi-select remove, save / load, and the sources-page mode UI.
      SURF-3; POOL-16.
- [x] F5 docs: ADR 0034 ("two scenario plays + one scheduler"), 0011/0025/0026
      corrected, POOL-15/16/17 + SURF-1/2/3 registered, README/spec/design
      updated.

### Cleanup pass (ADR 0042/0043, 2026-12-16)

- [x] P1 - source sync moved out of the resolve read path to explicit events:
      `ensureBackgroundPlaybackWorkspace()` is read-only; `syncBackgroundWorkspaceSources()`
      runs at startup, workspace activation, mode actions/refresh and paired
      foreground source edits (store hook wired by `BackgroundPlaybackBootstrap`).
      ADR 0042; POOL-18; `test/bg_source_sync_events_test.dart`.
- [x] P2 - retired the background provider/feed shell: `BackgroundPlaybackFeed`
      and `PlaybackProviderRegistry.background` are deleted; the store + pool is
      the sole 副音 queue/transport engine and position writes go through
      `bookBackgroundCurrentOccurrence` (ADR 0043; FIX-12; FIX-6 superseded).
- [x] C3 acceptance closed: bounded step/jump page reads (`test/bg_step_cost_test.dart`)
      and panel-close continuity (`test/bg_panel_close_test.dart`); POOL-19/20.
- [x] Default control target: starting 副音 keeps the controls on the video
      unless the auto-focus switch is on (ENG-7, ADR 0044).

### Working notes (read after compaction)

- Baseline: the full suite is **6092 passing** (auto-focus defaults off +
  source-sync events + bg runtime cleanup landed; P7's expected-landing
  refactor is deferred); `check-bg-rules.ps1` is **114 rows**;
  `check-scenario-playback-rules.ps1` is **51 rows**; schema **57**.
- The surface-sync cleanup landed (ADR 0042/0043): source sync is explicit,
  the background provider/feed shell is gone, and the store+pool owns the 副音
  runtime. Remaining deferred work is P7's expected-landing refactor only.
- `DbModule.init` runs ONCE per process (`late final` fields): a test file that
  needs it uses `setUpAll`, or injects repos instead.
- Store-free widget tests mount the bg runtime without a DB: any new
  `usePlaybackScenarioStore()` read during build must be guarded by
  `DbModule.isReady` (see `BgQueueSyncObserver._scenarioRevision`).
- `*.freezed.dart` / `*.g.dart` are gitignored, but codegen is still mandatory
  after a Freezed/Drift source change.
- Every commit's pre-commit hook bumps `android/version.properties` and syncs
  `pubspec.yaml`'s `+N`: rebuild the APK AFTER the last commit.

Verification after each stage: `flutter analyze`, the bg/scenario/control test
files, then the full `flutter test`; `pwsh -NoProfile -File scripts/check-bg-rules.ps1`.
arm64 release: `flutter build apk --release --split-per-abi`; the artifact is
`build/app/outputs/flutter-apk/app-arm64-v8a-nini22p-release.apk` (the trailing
"Gradle build failed to produce an .apk" message is a flavor-name mismatch, not
a build failure - verify the zip contains only `lib/arm64-v8a/*`).

## Done

- [x] Second independent engine.
- [x] Candidate pool on the reserved tag view, VM overlay off.
- [x] Bounded window queue.
- [x] Mapping timelines and the A/P/B editor.
- [x] Automatic alignment from the two real durations.
- [x] Two-axis progress lock.
- [x] Fake-cut coexistence.
- [x] Secondary seeks/steps share the foreground path: mpv tuning on both
      engines, native relative steps, frame-step parity, step transport hold,
      manual-switch head anchor (ADR 0024, 2026-12-10).
- [x] 副音 workspace owns its source set: the reserved tag plus a source-level
      foreground mirror (ADR 0025, `POOL-10`).
- [x] 副音 queue pages its own scenario: bounded `resolvePageFor`, identity
      anchor across order changes, one stream for the runtime and the panel
      (ADR 0026, `POOL-11`).

## Accepted gaps

Rows whose only coverage is `M` or `-:`:

- `APB-8` - the ring feel is `M:device checklist#ring`; the drawn handle and
  the hit area can only be judged on a device.
- `PLAT-4` - probe progress timing is `-:visual timing only` plus
  `M:device checklist#probe`.

File-level `F:` tokens are not gaps; they are a fallback for tests whose names
are generated, and they still prove the file exists.
