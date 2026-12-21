import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/controller/background_playback_bootstrap.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/view/browser/background_queue_binding.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';

import 'helpers/sqlite3_loader.dart';

/// ADR 0042: source-row syncing is an explicit event, never a side effect of
/// resolving/reading the 副音 queue or saving its position.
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
      BackgroundPlaybackBootstrap.resetForTests();
      BackgroundPlaybackBootstrap.init();
    }, (Object e, StackTrace st) {});
  });

  tearDownAll(() => db.close());

  setUp(() async {
    for (final t in const [
      'media_nodes',
      'scenario',
      'scenario_sources',
      'scenario_explicit_items',
      'scenario_excludes',
      'scenario_state',
      'scenario_queue_builds',
      'scenario_shared_index',
      'media_orders',
    ]) {
      await db.customStatement('DELETE FROM $t');
    }
    await usePlaybackScenarioStore().refreshScenarios();
  });

  Future<List<String>> backgroundPaths(String bgId) async => [
        for (final s in await DbModule.scenarioRepo.getSources(bgId))
          s.path,
      ];

  test('resolving the background pool never writes source rows', () async {
    final fg = await ensurePlaybackWorkspace();
    final bg = await ensureBackgroundPlaybackWorkspace();
    final store = usePlaybackScenarioStore();
    await store.setBackgroundSourceMode(
        bg.id, BackgroundSourceMode.foregroundOnly);
    await store.setBackgroundSyncMode(bg.id, BackgroundSyncMode.automatic);
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's1', path: 'Anime');
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's2', path: 'Drama');
    final revisionBefore = store.state.sourceScanRevision;

    await ensureBackgroundPlaybackWorkspace();
    await BackgroundScenarioPool.shared.window();
    await BackgroundScenarioPool.shared.windowAt(0);
    await BackgroundScenarioPool.shared.resolvePage(0, 10);
    final binding = BackgroundQueueBinding(scenarioId: bg.id);
    addTearDown(binding.dispose);
    await binding.resolvePage(page: 0, pageSize: 10);

    expect(await backgroundPaths(bg.id), isEmpty,
        reason: 'a read/resolve path must not write the mirror');
    expect(store.state.sourceScanRevision, revisionBefore,
        reason: 'a read path must not signal a queue refetch');
  });

  test('an explicit sync event applies the foreground mirror once', () async {
    final fg = await ensurePlaybackWorkspace();
    final bg = await ensureBackgroundPlaybackWorkspace();
    final store = usePlaybackScenarioStore();
    await store.setBackgroundSourceMode(
        bg.id, BackgroundSourceMode.foregroundOnly);
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's1', path: 'Anime');
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's2', path: 'Drama');
    final revisionBefore = store.state.sourceScanRevision;

    expect(await syncBackgroundWorkspaceSources(), isTrue);
    expect(await backgroundPaths(bg.id), ['Anime', 'Drama']);
    final revisionAfter = store.state.sourceScanRevision;
    expect(revisionAfter, greaterThan(revisionBefore),
        reason: 'a changed mirror signals one queue refetch');

    expect(await syncBackgroundWorkspaceSources(), isFalse);
    expect(store.state.sourceScanRevision, revisionAfter,
        reason: 'a repeated sync writes nothing and signals nothing');
  });

  test('a foreground source edit syncs the paired background workspace',
      () async {
    final fg = await ensurePlaybackWorkspace();
    final bg = await ensureBackgroundPlaybackWorkspace();
    final store = usePlaybackScenarioStore();
    await store.setBackgroundSourceMode(
        bg.id, BackgroundSourceMode.foregroundOnly);
    await store.setBackgroundSyncMode(bg.id, BackgroundSyncMode.automatic);

    await store.addSourceFor(
      fg.id,
      storageId: 's1',
      path: 'Anime',
      recursive: true,
    );
    expect(await backgroundPaths(bg.id), ['Anime'],
        reason: 'the store edit event mirrors the row to the paired 副音');

    final fgRow = (await store.getSources(fg.id)).single;
    await store.removeSource(fgRow.id);
    expect(await backgroundPaths(bg.id), isEmpty,
        reason: 'removing a foreground source mirrors the removal');

    final other = await store.createScenario('other');
    await store.addSourceFor(other.id, storageId: 's9', path: 'Other');
    expect(await backgroundPaths(bg.id), isEmpty,
        reason: 'editing an unrelated scenario is not a mirror event');
  });
}
