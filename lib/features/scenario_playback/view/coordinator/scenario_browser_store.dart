import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';

part 'scenario_browser_store.freezed.dart';

/// Display modes of the scenario browser.
///
/// The coordinator renders one sub-interface at a time (whole-interface
/// replacement, like storage list <-> files paged browser).
///
/// [ScenarioBrowserMode.queue] is transient and entered via
/// [ScenarioBrowser.modeQueueOverride] — it is never stored here. The
/// persisted modes are [sources]/[browse] (scenario manage) and [preview]
/// (transient preview page; also not persisted beyond the current session).
enum ScenarioBrowserMode { queue, sources, browse, preview, search }

@freezed
abstract class ScenarioBrowserState with _$ScenarioBrowserState {
  const factory ScenarioBrowserState({
    @Default(ScenarioBrowserMode.queue) ScenarioBrowserMode mode,

    /// Temporary page currently rendered inside a queue-override browser, per
    /// surface target. Null entry = no queue-override browser is mounted for
    /// that target. Deliberately NOT the persisted [mode]: the queue button
    /// must never pollute the scenario manager's state, yet Search/Manage
    /// inside the queue must still be able to switch the visible page IN PLACE
    /// (a route replacement in the docked case would pop the ROOT route -
    /// white screen, player unmounted).
    ///
    /// Keyed by target because the 副音 dock and the foreground popup can be
    /// mounted at the same time: one shared slot let them switch each other's
    /// page.
    @Default(<ScenarioSurfaceTarget, ScenarioBrowserMode>{})
    Map<ScenarioSurfaceTarget, ScenarioBrowserMode> queueOverrideModes,
  }) = _ScenarioBrowserState;
}

/// Ephemeral UI state controlling which sub-interface the scenario browser
/// shows. Per-sub-interface state lives in each sub-interface's own
/// data source / page.
class ScenarioBrowserStore extends Store<ScenarioBrowserState> {
  ScenarioBrowserStore() : super(const ScenarioBrowserState());

  /// Seed for the next Browse (Layer-2) entry: the storage/path a Layer-1
  /// source/exclude navigated from. Read once by the browse page. Keyed by
  /// target so two mounted browsers never consume each other's seed.
  final Map<ScenarioSurfaceTarget, ({String? storageId, String? path})>
      _browseSeeds = {};

  String? browseStorageIdFor(ScenarioSurfaceTarget target) =>
      _browseSeeds[target]?.storageId;

  String? browsePathFor(ScenarioSurfaceTarget target) =>
      _browseSeeds[target]?.path;

  /// Scenario whose resolved queue the temporary preview page renders, per
  /// target. Read once by the preview page; never persisted (preview is
  /// regenerated fresh from scenario data each time it is opened).
  final Map<ScenarioSurfaceTarget, String> _previewScenarioIds = {};

  String? previewScenarioIdFor(ScenarioSurfaceTarget target) =>
      _previewScenarioIds[target];

  /// Mode active before the preview was opened, per target. The preview's
  /// back/exit restores it (e.g. `sources`); null falls back to the storagedb
  /// tabs.
  final Map<ScenarioSurfaceTarget, ScenarioBrowserMode?> _previewReturnModes =
      {};

  ScenarioBrowserMode? previewReturnModeFor(ScenarioSurfaceTarget target) =>
      _previewReturnModes[target];

  void setMode(ScenarioBrowserMode mode) {
    set(state.copyWith(mode: mode));
  }

  /// Current queue-override page of [target] (null when no override browser is
  /// mounted for it).
  ScenarioBrowserMode? queueOverrideMode(
          [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) =>
      state.queueOverrideModes[target];

  /// True while a `modeQueueOverride` browser (floating queue popup / docked
  /// queue panel) is mounted for [target] - queue Search/Manage actions must
  /// switch pages via [setQueueOverrideMode] instead of writing the persisted
  /// [mode].
  bool queueOverrideActive(
          [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) =>
      state.queueOverrideModes[target] != null;

  void setQueueOverrideMode(ScenarioBrowserMode mode,
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    set(state.copyWith(
      queueOverrideModes: {
        ...state.queueOverrideModes,
        target: mode,
      },
    ));
  }

  /// Mounted queue-override browsers per target. The dock and the floating
  /// queue popup of the same target share one slot, so it must survive until
  /// the last holder unmounts (an unmount used to reset the other surface).
  final Map<ScenarioSurfaceTarget, int> _queueOverrideHolders = {};

  /// Registers one mounted queue-override browser for [target]. Seeds the
  /// slot at the queue when empty; an already-open page is shared as-is, so
  /// opening a second surface joins it instead of resetting the first.
  void acquireQueueOverride(
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    _queueOverrideHolders[target] = (_queueOverrideHolders[target] ?? 0) + 1;
    if (state.queueOverrideModes[target] == null) {
      setQueueOverrideMode(ScenarioBrowserMode.queue, target);
    }
  }

  /// Releases one holder of [target]'s override slot. Clears the slot only
  /// when the last holder leaves; a release with no holder is a no-op.
  void releaseQueueOverride(
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    final count = _queueOverrideHolders[target] ?? 0;
    if (count <= 0) return;
    if (count > 1) {
      _queueOverrideHolders[target] = count - 1;
      return;
    }
    _queueOverrideHolders.remove(target);
    final next = {...state.queueOverrideModes}..remove(target);
    set(state.copyWith(queueOverrideModes: next));
  }

  /// Explicit reset (tests / forced teardown): clears both the slot and any
  /// holder count, so later releases do not underflow.
  void resetQueueOverride(
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    _queueOverrideHolders.remove(target);
    final next = {...state.queueOverrideModes}..remove(target);
    set(state.copyWith(queueOverrideModes: next));
  }

  /// Sets the scenario whose resolved queue the temporary preview page renders.
  void setPreviewScenarioId(String scenarioId,
          [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    _previewScenarioIds[target] = scenarioId;
  }

  /// Records the mode active before the preview so back can restore it.
  void setPreviewReturnMode(ScenarioBrowserMode? mode,
          [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    _previewReturnModes[target] = mode;
  }

  /// Seeds the Layer-2 browse to start at [storageId]/[path] instead of the
  /// storage list.
  void setBrowseSeed({
    String? storageId,
    String? path,
    ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground,
  }) {
    _browseSeeds[target] = (storageId: storageId, path: path);
  }

  /// One-shot flag: manager was entered from the playing queue. The next back
  /// on the Layer-1 sources page returns to the queue; after consuming, later
  /// backs fall through to tabs. Mirrors the one-shot restore seeds. Keyed by
  /// target so a queue-owned 副音 manager never changes the foreground's back.
  final Set<ScenarioSurfaceTarget> _managerEnteredFromQueue = {};

  void setManagerEnteredFromQueue(bool v,
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    if (v) {
      _managerEnteredFromQueue.add(target);
    } else {
      _managerEnteredFromQueue.remove(target);
    }
  }

  bool consumeManagerEnteredFromQueue(
      [ScenarioSurfaceTarget target = ScenarioSurfaceTarget.foreground]) {
    return _managerEnteredFromQueue.remove(target);
  }
}

ScenarioBrowserStore useScenarioBrowserStore() =>
    create(() => ScenarioBrowserStore());
