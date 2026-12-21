# Background playback - design

## 1. Shape of the slice

```
lib/features/background_playback/
  model/        state, domain, enums, db
  store/        the one store (queue math, mutations)
  engine/       engine + declarative scope + pure logic
  services/     pool, window, policy, alignment, probes
  resolver/     pure mapping/editor math
  view/         runtime observer, quick bar, editor, manager
  actions/      launch/stop entry points
  contributions/ settings definitions
```

The feature is a vertical slice. Cross-cutting pieces it touches are the player
page, the VM bridge, the tag view resolver, the metadata settings engine, and
the drift layer.

## 2. Pipeline

```
enable -> resolve window -> store.startWithCandidates
       -> engine.open(file) -> auto-align -> run
       -> mapping overlay (saved segment) -> boundary -> retarget
```

1. **Enable.** `BackgroundPlaybackActions` resolves the candidate window and
   starts the store with it.
2. **Store.** The store picks a start index, sets the queue, anchor and target,
   and persists the session position.
3. **Engine.** `BackgroundPlaybackScope` sees `enabled` and opens the file.
4. **Align.** `BackgroundRuntimeScope` derives the anchor from the two real
   durations and seeks once.
5. **Run.** Position samples go through the sync policy; scope and pool changes
   are reconciled.
6. **Mapping.** `MappingScope` resolves the effective segment and prefers the
   mapped file over the natural queue entry.
7. **Boundary.** Natural completion advances, repeats or hands the pair back.
8. **Retarget.** The router sends navigation to the background store while the
   background owns the controls.

## 3. Data model

| Layer | Holds | Key |
| --- | --- | --- |
| KV JSON | queue, window, index, ratio, rate, shuffle, repeat | `bg_playback_state` |
| meta AUX | preferences (`bg.*`) | metadata settings rows |
| `bg_mappings` | one saved timeline per foreground file | `UNIQUE(storage_id, path)` |
| `bg_mapping_segments` | segments, cascade-deleted | parent row id |

Session-only fields are excluded from JSON and from AUX. Legacy rows
(`progressLock`, `vmAlignRule`, `alignDefault`) migrate but no longer drive
behaviour.

## 4. Invariants

- The store never calls a player; the engine is driven from state.
- The candidate pool is never merged through Virtual Media.
- Shuffle is the 副音 scenario's own (`order` + seed); the pool applies no
  view override and the store only mirrors it for synchronous reads.
- A membership write is coalesced before it reaches the queue.
- Overlapping segments resolve by highest `activeSeq`, tie-broken by foreground
  start then id.
- A background file swap keeps the A/B span and the offset byte-identical.
- The foreground file may stay in the candidate membership but is excluded at
  selection.
- The pair is in effect only when enabled, gate open, in scope, not exhausted
  and not at a terminal queue end.
- A source row is written by the sync only in a synchronized mode; a custom
  workspace is never rewritten by it. Syncing runs only on explicit events;
  resolving a page, locating a file, sliding the window and saving a position
  never write source rows (ADR 0042).

## 5. Two scenario plays

`PlaybackInstance` is a scenario plus a transport: the foreground and 副音 are
two instances, and the scheduler (alignment, projection, mixing) is the only
component that talks to both. The user-facing surface is shared:

- `ScenarioSurfaceTarget` addresses an instance; nothing reads the global
  active scenario directly (scenario-playback ADR 0017).
- `ScenarioQueueBinding` answers what the shared queue needs from an instance:
  its page source, current row, follow identity, tap transport, row decoration
  and save workspace. `ForegroundQueueBinding` keeps the historical behaviour;
  `BackgroundQueueBinding` pages the 副音 workspace (read-only resolve: the
  source sync is an explicit event, ADR 0042), marks the engine's audible file
  (mapped > engine > natural) and jumps through `jumpToOccurrence`.
- `ScenarioSurfacePolicy` carries the CLOSED capability list. Parity is the
  default; 副音 closes only VM merge, set-as-active-foreground,
  open-in-new-window and the storagedb scenario tab (ADR 0034).
- Source and sync modes live on the 副音 scenario row (ADR 0033). A synced mode
  makes the source list read-only; loading a scenario switches it to custom.
- The 副音 runtime is `BackgroundPlaybackStore` + `BackgroundScenarioPool`: no
  second `ScenarioPlaybackProvider` instance or feed drives it. Its scenario
  position write goes through the explicit `bookBackgroundCurrentOccurrence`
  helper attached as the store's bookkeeper (ADR 0043).

### 5.1 Source sync events

`ensureBackgroundPlaybackWorkspace()` only resolves/claims the workspace row.
`syncBackgroundWorkspaceSources({forceSync})` applies the mode gate and writes
the mirror only on change, signalling one queue refetch. It is called at
startup after identity load, on entry/workspace activation, by the source-mode
actions and explicit refresh, and by the store's foreground source-edit hook
(`PlaybackScenarioStore.attachSourceRowsChangedHook`, wired in
`BackgroundPlaybackBootstrap.init`; it syncs only when the edited scenario is
the current paired foreground workspace).

## 6. Picture layouts

`BackgroundPlaybackVideoSurface` is a dumb positioned renderer: `player.dart`
resolves ONE `BgSurfaceLayout` (`services/bg_surface_layout.dart`) for both
pictures and hands the 副音 rect to the surface.

The picture action has ONE owner: `BackgroundPlaybackStore.toggleBgPicture()`
and the derived `bgPictureShown`. Fullscreen arms `showBgVideo` and flips the
display target; pip/split toggle `showBgVideo` only. The control-bar menu,
quick bar and segment-edit panel all call it.

A surface order/definition change goes through
`BackgroundQueueBinding.onSurfaceOrderChanged`, which
(`BackgroundPlaybackStore.onSurfaceOrderChanged`) refreshes the repeat/shuffle
mirror AND re-resolves the runtime window around the playing file in the new
order; the shared queue menu reports every order/definition toggle there.

- fullscreen: the foreground rect and fit are the historical ones; the 副音
  picture covers the area while `bgOwnsDisplay` (the display target).
- pip: the 副音 window is `bgPipSizePercent` of the area per axis, anchored in
  the `BgPipAnchor` cell with an inset clamped to 8-24 px.
- split: the usable axis minus a 2 px gap is divided by
  `bgSplitPrimaryPercent` along `BgSplitAxis` (foreground keeps the primary
  share).
- pip/split are driven by `showBgVideo && bgPairInEffect`; degradation keeps
  one picture (no 副音 picture -> foreground whole; no foreground picture or a
  < 120 px area -> 副音 whole).
- The four options are shared-KV fields, clamped on load and on write, and
  their settings rows are gated on the chosen layout.

## 7. Anti-patterns

- A second boolean that means "armed" and "playing" at once. Use the axes.
- Writing the resolved shuffle order into the tag view or another scenario's
  rows (the 副音 workspace's own order is the exception).
- Re-clamping A/B when the background file is replaced.
- Advancing the foreground episode from a background completion.
- Reusing the foreground player for the second track.
- Calling the source sync from a resolve/read path (ADR 0042).
- Adding a background provider/feed that claims to drive the 副音 queue
  (ADR 0043).

## 8. Cross-module boundaries

- `virtual_bg_link.dart` publishes the VM scope override and owns the tiled
  plan; the background module stays VM-agnostic.
- `TagViewResolver` is called with `withVmOverlay: false`; the 副音 queue
  itself pages the background scenario through `resolvePageFor` (never
  `ignoreScenario: true`).
- `PlaybackProviderRegistry` holds one foreground scenario provider and routes
  navigation through the background router; the 副音 runtime is store + pool
  (ADR 0043).
- The engine registers its disposer with `AppShutdown`.
