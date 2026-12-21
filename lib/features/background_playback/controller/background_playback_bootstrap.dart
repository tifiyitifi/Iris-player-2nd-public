import 'package:iris/features/background_playback/controller/background_playback_router.dart';
import 'package:iris/features/background_playback/services/background_position_writer.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider_registry.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';

/// One-time startup wiring of the 副音 playback subsystem (called right after
/// [PlaybackProviderRegistry.init] in app_startup):
/// - registers the background router so foreground nav actions retarget while
///   the control target is the background engine;
/// - attaches the explicit scenario-position bookkeeper (ADR 0043);
/// - attaches the foreground source-edit hook so the source mirror re-applies
///   on edit events, never inside a resolve read path (ADR 0042).
///
/// The candidate pool is no longer a registered source: it is resolved straight
/// from the background scenario (see `BackgroundScenarioPool`).
abstract final class BackgroundPlaybackBootstrap {
  static bool _done = false;

  static void init() {
    if (_done) return;
    _done = true;
    PlaybackProviderRegistry.registerBackgroundRouter(
      BackgroundPlaybackRouterImpl(),
    );
    // ADR 0043: the 副音 runtime owns its window/transport; only the scenario
    // position write is delegated to this helper.
    useBackgroundPlaybackStore().attachPositionBookkeeper(
      (entry, {required int index}) =>
          bookBackgroundCurrentOccurrence(entry, index: index),
    );
    // ADR 0042: a foreground source-row edit is an explicit sync event.
    usePlaybackScenarioStore().attachSourceRowsChangedHook(
      syncBackgroundSourcesAfterForegroundEdit,
    );
  }

  /// Test hook.
  static void resetForTests() => _done = false;
}
