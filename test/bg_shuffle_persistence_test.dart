import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_state.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/file.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';

import 'helpers/sqlite3_loader.dart';

/// ADR 0033: shuffle is the 副音 SCENARIO's (`order` + seed), not a
/// non-persisted view override in the 副音 store. The old in-memory value is
/// adopted ONCE so an enabled shuffle survives the upgrade, and turning it off
/// keeps the seed so the adoption cannot run again.
FileItem _f(String key) =>
    FileItem(name: key, uri: 'file:///$key', path: <String>[key]);

void main() {
  ensureSqlite3Loaded();
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await usePlaybackScenarioStore().initialized;
    await runZonedGuarded(() async {
      usePlayQueueStore();
      await usePlayQueueStore().initialized;
      useAppStore();
      await useAppStore().initialized;
      await useBackgroundPlaybackStore().initialized;
    }, (Object e, StackTrace st) {});
  });

  tearDownAll(() => db.close());

  test('shuffle lives on the 副音 scenario (and is adopted from the old KV once)',
      () async {
    final scenarioStore = usePlaybackScenarioStore();
    final bgStore = useBackgroundPlaybackStore();
    final bg = await ensureBackgroundPlaybackWorkspace();

    // A clean scenario row: sequential, no seed.
    var scenario = (await scenarioStore.getScenario(bg.id))!;
    await DbModule.scenarioRepo
        .updateScenario(scenario.copyWith(order: PlaybackOrder.sequential));
    await DbModule.scenarioRepo
        .updateState(ScenarioState(scenarioId: bg.id));

    // The old authority: the 副音 store's KV (shuffle defaults ON).
    bgStore.set(bgStore.state.copyWith(shuffle: true, shuffleSeed: 4242));

    await bgStore.enableWithQueue([_f('a'), _f('b')]);

    scenario = (await scenarioStore.getScenario(bg.id))!;
    var state = await scenarioStore.getState(bg.id);
    expect(scenario.order, PlaybackOrder.shuffled,
        reason: 'the enabled shuffle is written to the scenario, not dropped');
    expect(state?.shuffleSeed, 4242);

    // The pool reads the scenario as-is: no 副音-specific view override.
    final viaPool = await BackgroundScenarioPool.shared.resolvePage(0, 5);
    final viaStore =
        await scenarioStore.resolvePageFor(bg.id, page: 0, pageSize: 5);
    expect(
      viaPool.items.map((e) => e.mediaKey).toList(),
      viaStore.items.map((e) => e.mediaKey).toList(),
    );

    // OFF writes sequential and KEEPS the seed.
    await bgStore.toggleShuffle();
    scenario = (await scenarioStore.getScenario(bg.id))!;
    state = await scenarioStore.getState(bg.id);
    expect(scenario.order, PlaybackOrder.sequential);
    expect(state?.shuffleSeed, 4242);

    // A later resolve does not re-enable it: the kept seed marks the adoption
    // as done.
    await bgStore.enableWithQueue([_f('a'), _f('b')]);
    scenario = (await scenarioStore.getScenario(bg.id))!;
    expect(scenario.order, PlaybackOrder.sequential);

    // ON again writes a fresh seed.
    await bgStore.toggleShuffle();
    scenario = (await scenarioStore.getScenario(bg.id))!;
    state = await scenarioStore.getState(bg.id);
    expect(scenario.order, PlaybackOrder.shuffled);
    expect(state?.shuffleSeed, isNot(4242));
  });
}
