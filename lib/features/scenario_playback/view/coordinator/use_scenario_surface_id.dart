import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';

/// Reactive [resolveScenarioSurfaceId] for widgets.
///
/// The background id is selected as the DERIVED id (not [activeEntryId] alone):
/// it also depends on the scenario list, and `refreshScenarios()` keeps a
/// still-valid active id, so a workspace created or replaced in this process
/// notified nothing an id-only subscription could see.
String? useScenarioSurfaceId(ScenarioSurfaceTarget target) {
  final context = useContext();
  final store = usePlaybackScenarioStore();
  if (target == ScenarioSurfaceTarget.background) {
    // The per-entry pairing lives on the identity store: switching entries
    // re-resolves the workspace without touching the scenario list.
    useAppIdentityStore().select(context, (s) => s.activeEntryId);
    return store.select(context, (_) => currentBackgroundWorkspace(store)?.id);
  }
  return store.select(context, (s) => s.activeScenarioId);
}
