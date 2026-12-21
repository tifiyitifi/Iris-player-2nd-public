import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_surface_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';

/// The capability policy of [target]'s surface (ADR 0034).
///
/// One resolver for every surface: the closed list is data, and a new
/// restriction is added in [ScenarioSurfacePolicy], never at a call site.
ScenarioSurfacePolicy policyFor(ScenarioSurfaceTarget target) =>
    switch (target) {
      ScenarioSurfaceTarget.foreground => ScenarioSurfacePolicy.foreground,
      ScenarioSurfaceTarget.background => ScenarioSurfacePolicy.background,
    };

/// The scenario id a surface with [target] addresses, or null when it is not
/// resolved yet.
///
/// Foreground keeps the historical meaning ([PlaybackScenarioStoreState.
/// activeScenarioId]); background resolves the workspace paired with the
/// current playback context (an independent entry's own row, else the default
/// background workspace). Read-only: callers that need the row to exist use
/// [ensureScenarioSurfaceId] first.
String? resolveScenarioSurfaceId(ScenarioSurfaceTarget target) {
  final store = usePlaybackScenarioStore();
  return switch (target) {
    ScenarioSurfaceTarget.foreground => store.state.activeScenarioId,
    ScenarioSurfaceTarget.background =>
      currentBackgroundWorkspace(store)?.id,
  };
}

/// Like [resolveScenarioSurfaceId], but lazily creates the addressed workspace
/// (background only - the foreground workspace is resolved by the playback
/// entry points) and returns its id.
Future<String?> ensureScenarioSurfaceId(ScenarioSurfaceTarget target) async {
  switch (target) {
    case ScenarioSurfaceTarget.foreground:
      return resolveScenarioSurfaceId(target);
    case ScenarioSurfaceTarget.background:
      final bg = await ensureBackgroundPlaybackWorkspace();
      return bg.id;
  }
}
