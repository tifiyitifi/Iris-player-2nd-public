import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';

import 'helpers/sqlite3_loader.dart';

/// ADR 0033/0042: the source sync is gated by the workspace's modes and runs
/// only on explicit events. In `manual` it only runs on the explicit refresh;
/// in `custom` it never runs; `automatic` applies on an explicit sync event.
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
    }, (Object e, StackTrace st) {});
  });

  tearDownAll(() => db.close());

  Future<List<String>> backgroundPaths(String bgId) async => [
        for (final s in await DbModule.scenarioRepo.getSources(bgId))
          s.path,
      ];

  test('manual sync waits for the explicit refresh; custom never writes',
      () async {
    final store = usePlaybackScenarioStore();
    // Resolve the foreground workspace first so the mirror has something to
    // pair with.
    final fg = await ensurePlaybackWorkspace();
    final bg = await ensureBackgroundPlaybackWorkspace();

    await store.setBackgroundSourceMode(
        bg.id, BackgroundSourceMode.foregroundOnly);
    await store.setBackgroundSyncMode(bg.id, BackgroundSyncMode.manual);

    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's1', path: 'Anime');
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's2', path: 'Drama');

    // Manual: an automatic-mode sync event (not forced) does not touch rows.
    await syncBackgroundWorkspaceSources();
    expect(await backgroundPaths(bg.id), isEmpty);

    // The explicit refresh does.
    await syncBackgroundWorkspaceSources(forceSync: true);
    expect(await backgroundPaths(bg.id), ['Anime', 'Drama']);

    // Custom: even a refresh writes nothing.
    await store
        .setBackgroundSourceMode(bg.id, BackgroundSourceMode.custom);
    await DbModule.scenarioRepo
        .addSource(scenarioId: fg.id, storageId: 's3', path: 'Movie');
    await syncBackgroundWorkspaceSources(forceSync: true);
    expect(await backgroundPaths(bg.id), ['Anime', 'Drama'],
        reason: 'custom owns the rows: the sync must not add or remove any');

    // Automatic resumes the mirror on the next explicit sync event.
    await store.setBackgroundSourceMode(
        bg.id, BackgroundSourceMode.foregroundOnly);
    await store.setBackgroundSyncMode(bg.id, BackgroundSyncMode.automatic);
    await syncBackgroundWorkspaceSources();
    expect(await backgroundPaths(bg.id), ['Anime', 'Drama', 'Movie']);
  });
}
