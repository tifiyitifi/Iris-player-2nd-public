import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/control_target.dart';
import 'package:iris/features/background_playback/services/bg_resource_defaults.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/utils/app_instance.dart';

import 'helpers/sqlite3_loader.dart';

/// Turning shuffle OFF in the shared queue menu must survive the next 副音
/// start. The one-time adoption used to infer "not adopted yet" from the
/// scenario's own shape, which that menu also produces, so it re-enabled the
/// user's OFF with the old seed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  late AppDatabase db;
  late PlaybackScenarioStore scenarios;

  // DbModule wires late-final singletons: initialize ONCE for the whole file.
  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await MetaSettingsModule.init(db);
  });

  tearDownAll(() => db.close());

  setUp(() async {
    for (final t in const ['scenario', 'scenario_state', 'setting_values']) {
      await db.customStatement('DELETE FROM $t');
    }
    setKvStoreForTest(MemoryKvStore());
    AppInstance.debugReset();
    scenarios = PlaybackScenarioStore();
    await scenarios.initialized;
  });

  tearDown(() {
    resetKvStoreForTest();
    AppInstance.debugReset();
  });

  Future<String> sequentialScenario() async {
    final ws = await scenarios.createScenario('bg');
    await scenarios.setOrderFor(ws.id, PlaybackOrder.sequential);
    return ws.id;
  }

  test('an explicit shuffle OFF is never re-enabled by the next start',
      () async {
    final id = await sequentialScenario();
    // The user turned shuffle OFF through the shared menu: sequential + no seed
    // in the scenario, while the 副音 mirror still remembers the old ON.
    await MetaSettingsModule.saveBgRow(kBgShuffleAdoptedMarker, 'true');
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      controlTarget: ControlTarget.background,
      shuffle: true,
      shuffleSeed: 4242,
    ));

    await bg.syncSurfacePrefs(id);

    final row = await scenarios.getScenario(id);
    expect(row?.order, PlaybackOrder.sequential,
        reason: 'the adoption must not rewrite the user\'s order');
    expect((await scenarios.getState(id))?.shuffleSeed, isNull);
    expect(bg.state.shuffle, isFalse,
        reason: 'the mirror follows the scenario, not its own memory');
  });

  test('a surface order choice retires the adoption before it can run',
      () async {
    final id = await sequentialScenario();
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    // An upgrade install: the mirror still says ON, no marker yet.
    bg.set(bg.state.copyWith(shuffle: true, shuffleSeed: 4242));

    // The shared menu wrote the scenario row (e.g. a concrete sort) and calls
    // the surface hook: that write is the user's explicit choice.
    await bg.onSurfaceOrderChanged(id);

    final row = await scenarios.getScenario(id);
    expect(row?.order, PlaybackOrder.sequential,
        reason: 'the adoption must not rewrite the just-made choice');
    expect((await scenarios.getState(id))?.shuffleSeed, isNull);
    final rows = await MetaSettingsModule.loadBgRows();
    expect(rows[kBgShuffleAdoptedMarker], isNotNull,
        reason: 'the surface choice retires the adoption for good');
  });

  test('a legacy mirror still adopts the old shuffle exactly once', () async {
    final id = await sequentialScenario();
    // No marker yet: this install predates the scenario-owned shuffle, so the
    // cached ON is the only record of the user's choice and must be adopted.
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      controlTarget: ControlTarget.background,
      shuffle: true,
      shuffleSeed: 4242,
    ));

    await bg.syncSurfacePrefs(id);

    final row = await scenarios.getScenario(id);
    expect(row?.order, PlaybackOrder.shuffled);
    expect((await scenarios.getState(id))?.shuffleSeed, 4242);
    expect(bg.state.shuffle, isTrue);

    // The adoption wrote its marker, so a second OFF is now permanent.
    final rows = await MetaSettingsModule.loadBgRows();
    expect(rows[kBgShuffleAdoptedMarker], isNotNull);
  });
}
