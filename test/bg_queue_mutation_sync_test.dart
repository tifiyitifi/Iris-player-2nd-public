import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/view/browser/background_queue_binding.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/foreground_queue_binding.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/utils/app_instance.dart';

import 'helpers/sqlite3_loader.dart';

/// A queue mutation revalidates the ADDRESSED instance only.
///
/// The shared queue data source used to construct a foreground provider for
/// every mutation, so a removal in the Sub Audio queue advanced the foreground
/// while the Sub Audio runtime kept the removed entry.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  late AppDatabase db;
  late PlaybackScenarioStore scenarios;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });

  tearDownAll(() => db.close());

  setUp(() async {
    for (final t in const ['scenario', 'scenario_state', 'scenario_sources']) {
      await db.customStatement('DELETE FROM $t');
    }
    setKvStoreForTest(MemoryKvStore());
    AppInstance.debugReset();
    // The binding resolves the store through the same singleton accessor, so
    // the test must read that instance, not a private one.
    scenarios = usePlaybackScenarioStore();
    await scenarios.initialized;
  });

  tearDown(() {
    resetKvStoreForTest();
    AppInstance.debugReset();
  });

  test('a Sub Audio queue mutation signals the source revision', () async {
    final bg = await scenarios.createScenario('bg');
    final binding = BackgroundQueueBinding(scenarioId: bg.id);
    addTearDown(binding.dispose);
    final before = scenarios.state.sourceScanRevision;

    await binding.syncAfterQueueMutation();

    expect(scenarios.state.sourceScanRevision, before + 1,
        reason: 'the Sub Audio queue-sync observer reconciles from it');
  });

  test('a Sub Audio queue mutation never advances the foreground provider',
      () async {
    final bg = await scenarios.createScenario('bg');
    final fg = await scenarios.createScenario('fg');
    await scenarios.setActiveScenario(fg.id);
    final binding = BackgroundQueueBinding(scenarioId: bg.id);
    addTearDown(binding.dispose);
    final version = scenarios.state.playbackVersion;

    await binding.syncAfterQueueMutation();

    expect(scenarios.state.playbackVersion, version,
        reason: 'the foreground revalidation was the bug');
    expect(scenarios.state.activeScenarioId, fg.id);
  });

  test('a foreground queue mutation for a non-active scenario is a no-op',
      () async {
    final fg = await scenarios.createScenario('fg');
    final other = await scenarios.createScenario('other');
    await scenarios.setActiveScenario(fg.id);
    final binding = ForegroundQueueBinding(scenarioId: other.id);
    final version = scenarios.state.playbackVersion;

    await binding.syncAfterQueueMutation();

    expect(scenarios.state.playbackVersion, version,
        reason: 'no live player exists for a non-active scenario');
  });
}
