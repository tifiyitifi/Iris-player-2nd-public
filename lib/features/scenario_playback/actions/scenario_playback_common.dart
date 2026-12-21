/// Shared internals of the scenario-driven play actions (override / append /
/// resolved). Kept here so the focused action modules stay thin and no caller
/// needs to reach into the other modules' privates.
library;

import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/background_playback/services/background_scenario_sources.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider_registry.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/file.dart';
import 'package:iris/utils/path_conv.dart';

/// The canonical source-spec type lives in the model layer so the repository,
/// the store and the actions share exactly ONE definition. Re-exported here for
/// the action modules that import this library.
export 'package:iris/features/scenario_playback/model/domain/scenario_source_spec.dart'
    show ScenarioSourceSpec;

/// Ensures the SystemPlaying workspace row exists and activates it.
Future<Scenario> ensureSystemPlayingScenario() async {
  final store = usePlaybackScenarioStore();
  final sys = await store.ensureSystemPlayingScenario();
  if (store.state.activeScenarioId != sys.id) {
    await store.setActiveScenario(sys.id);
  }
  return sys;
}

/// The workspace the CURRENT playback context uses: an active INDEPENDENT
/// entry's own workspace when one is active, otherwise SystemPlaying. Shared
/// entries resolve to SystemPlaying like the default icon.
///
/// Null only before any workspace row exists (e.g. fresh install with no data).
Scenario? currentPlaybackWorkspace(PlaybackScenarioStore store) {
  final identity = useAppIdentityStore();
  final entryId = identity.state.activeEntryId;
  final entry = entryId == null ? null : identity.entryById(entryId);
  if (entry != null && !entry.sharedWithDefault) {
    final id = store.claimedEntryWorkspaceId(entry.id) ??
        entry.workspaceScenarioId;
    if (id != null) {
      for (final s in store.state.scenarios) {
        if (s.id == id) return s;
      }
    }
  }
  return store.systemPlayingScenario;
}

/// Resolves and activates the workspace that a MANUAL scope play
/// (folder/lib/selection) and the resolved-item override should target.
///
/// - An active INDEPENDENT entry → its OWN workspace (so the entry keeps
///   saving its own state as the user plays).
/// - Otherwise → SystemPlaying.
Future<Scenario> ensurePlaybackWorkspace() async {
  final store = usePlaybackScenarioStore();
  final identity = useAppIdentityStore();
  final entryId = identity.state.activeEntryId;
  final entry = entryId == null ? null : identity.entryById(entryId);

  final Scenario ws;
  if (entry != null && !entry.sharedWithDefault) {
    // Every window plays the entry in its OWN row (primary: the canonical one).
    ws = await store.ensureWindowEntryWorkspace(
      entryId: entry.id,
      sharedId: entry.workspaceScenarioId,
    );
  } else {
    ws = await store.ensureSystemPlayingScenario();
  }
  if (store.state.activeScenarioId != ws.id) {
    await store.setActiveScenario(ws.id);
  }
  return ws;
}

/// The 副音 workspace the CURRENT playback context pairs with: an active
/// INDEPENDENT entry's own background workspace ([ScenarioKind.entryBackground]),
/// otherwise the default background workspace ([ScenarioKind.background]).
///
/// Shared entries resolve to the default, exactly like [currentPlaybackWorkspace]
/// resolves them to SystemPlaying.
Scenario? currentBackgroundWorkspace(PlaybackScenarioStore store) {
  final identity = useAppIdentityStore();
  final entryId = identity.state.activeEntryId;
  final entry = entryId == null ? null : identity.entryById(entryId);
  if (entry != null && !entry.sharedWithDefault) {
    final id = store.claimedEntryWorkspaceId(entry.id, background: true) ??
        entry.backgroundWorkspaceScenarioId;
    if (id != null) {
      for (final s in store.state.scenarios) {
        if (s.id == id) return s;
      }
    }
  }
  return store.backgroundWorkspace;
}

/// Ensures and returns the CURRENT context's 副音 workspace, lazily creating an
/// independent entry's own background workspace and persisting its id back onto
/// the entry (mirrors [ensurePlaybackWorkspace]). Preferences stay global; only
/// the queue/definition is per context, so this is the 副音 source to resolve.
///
/// Read-only with respect to the workspace's SOURCE ROWS: syncing them is an
/// explicit event ([syncBackgroundWorkspaceSources]), never a side effect of a
/// resolve/read path (ADR 0042).
Future<Scenario> ensureBackgroundPlaybackWorkspace() async {
  final store = usePlaybackScenarioStore();
  final identity = useAppIdentityStore();
  final entryId = identity.state.activeEntryId;
  final entry = entryId == null ? null : identity.entryById(entryId);
  final Scenario bg;
  if (entry != null && !entry.sharedWithDefault) {
    // The entry's canonical 副音 row owns the shared DEFINITION; this window
    // plays its own claimed row (primary: the canonical one).
    final canonical = await store
        .ensureEntryBackgroundWorkspace(entry.backgroundWorkspaceScenarioId);
    if (entry.backgroundWorkspaceScenarioId != canonical.id) {
      await identity.upsertEntry(
          entry.copyWith(backgroundWorkspaceScenarioId: canonical.id));
    }
    bg = await store.ensureWindowEntryWorkspace(
      entryId: entry.id,
      sharedId: canonical.id,
      background: true,
    );
  } else {
    bg = await store.ensureBackgroundWorkspace();
  }
  return bg;
}

/// Applies the current 副音 workspace's source modes on an EXPLICIT event:
/// startup, workspace/entry activation, a source/sync-mode action, the
/// 「同步刷新」 button, or a foreground source-row edit (ADR 0042).
///
/// The reserved 「副音备选」 tag and/or the source-level foreground mirror are
/// written according to [BackgroundSourceMode]. In [BackgroundSyncMode.manual]
/// the sync only runs when [forceSync] is set; a [BackgroundSourceMode.custom]
/// workspace is never touched. The mirror writes only when it changed, and one
/// queue refetch is signalled then.
Future<bool> syncBackgroundWorkspaceSources({bool forceSync = false}) async {
  final store = usePlaybackScenarioStore();
  // Startup calls this before any playback surface resolves; wait for the
  // scenario list so the paired foreground workspace is known.
  await store.ensureReady();
  final bg = await ensureBackgroundPlaybackWorkspace();
  final fg = currentPlaybackWorkspace(store);
  final sourceMode = bg.effectiveBackgroundSourceMode;
  final syncMode = bg.effectiveBackgroundSyncMode;
  final shouldSync = sourceMode != BackgroundSourceMode.custom &&
      (syncMode == BackgroundSyncMode.automatic || forceSync);
  if (!shouldSync) return false;
  final changed = await syncBackgroundScenarioSources(
    backgroundScenarioId: bg.id,
    foregroundScenarioId: fg?.id,
    mode: sourceMode,
  );
  if (changed) await store.notifyQueueRefetch();
  return changed;
}

/// A foreground source-row edit reached the store: re-apply the mirror only
/// when the edited scenario is the foreground workspace paired with the
/// current 副音 workspace (editing 副音's own rows or a saved scenario is not a
/// mirror trigger).
Future<void> syncBackgroundSourcesAfterForegroundEdit(
  String scenarioId,
) async {
  final store = usePlaybackScenarioStore();
  final fg = currentPlaybackWorkspace(store);
  if (fg == null || fg.id != scenarioId) return;
  await syncBackgroundWorkspaceSources();
}

/// Starts playback of [tapped] inside the (already configured) [scenario]
/// workspace via the scenario playback provider.
Future<void> playInScenario(
  Scenario scenario,
  FileItem tapped,
  String storageId,
  String itemPath,
) {
  // SAF single-picked files carry no segment path: their identity is the
  // document uri (see MediaNode.occurrencePath / backgroundOccurrencePath).
  // Fall back to the tapped file's uri when the caller omits itemPath, so the
  // scenario entry never collapses onto `storageId:` (the old empty-path bug).
  final sourcePath =
      itemPath.isNotEmpty ? itemPath : (tapped.uri.isNotEmpty ? tapped.uri : '');
  final canonical = canonicalOccurrencePath(sourcePath);
  final entry = PlaybackEntry(
    file: tapped,
    storageId: storageId,
    path: canonical,
    key: '$storageId:$canonical',
  );
  return PlaybackProviderRegistry.scenario.play(entry);
}

/// Clears the workspace's origin marker after a MANUAL scope play
/// (folder/lib/selection): the workspace no longer mirrors any saved
/// scenario, so Sync-back must be disabled and `playResolvedItem` must not
/// treat the stale origin as a direct mirror (E1/F2).
Future<void> resetManualScopeOrigin(String scenarioId) async {
  final store = usePlaybackScenarioStore();
  final state = await store.getState(scenarioId);
  if (state == null || state.originScenarioId == null) return;
  await store.updateState(state.copyWith(
    originScenarioId: null,
    importVersion: null,
    importedAt: null,
  ));
}
