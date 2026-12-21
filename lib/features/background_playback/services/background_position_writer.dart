import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/db_module.dart';

/// Books [entry] as the paired 副音 workspace's current occurrence.
///
/// ADR 0043: the 副音 runtime owns its queue/transport (store + pool); only
/// the scenario position write is delegated here, through the same id-explicit
/// store API the foreground uses. No second playback provider or feed sits
/// between the runtime and the scenario row.
Future<void> bookBackgroundCurrentOccurrence(
  PlaybackEntry entry, {
  required int index,
}) async {
  if (!DbModule.isReady) return;
  final store = usePlaybackScenarioStore();
  final scenarioId = currentBackgroundWorkspace(store)?.id;
  if (scenarioId == null) return;
  await store.setCurrentItemFor(
    scenarioId,
    occurrence: PlaybackOccurrenceId(
      storageId: entry.storageId,
      path: entry.path,
      occurrenceIndex: entry.occurrenceIndex,
    ),
    virtualPos: index,
  );
}
