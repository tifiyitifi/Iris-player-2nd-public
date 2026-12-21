import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/controller/background_playback_bootstrap.dart';
import 'package:iris/features/background_playback/services/background_position_writer.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider_registry.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/file.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';

import 'helpers/sqlite3_loader.dart';

/// ADR 0043: the 副音 runtime owns its queue/transport; scenario-position
/// writes are booked by one explicit helper, not by a second playback provider
/// or its one-row feed sink.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await runZonedGuarded(() async {
      usePlayQueueStore();
      await usePlayQueueStore().initialized;
      useAppStore();
      await useAppStore().initialized;
      useStorageStore();
      await useStorageStore().initialized;
    }, (Object e, StackTrace st) {});
    await usePlaybackScenarioStore().initialized;
    await usePlaybackScenarioStore().ensureReady();
    PlaybackProviderRegistry.init();
    BackgroundPlaybackBootstrap.resetForTests();
    BackgroundPlaybackBootstrap.init();
  });

  tearDownAll(() async {
    await db.close();
  });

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

  test('the explicit position helper books the paired background scenario',
      () async {
    final fg = await ensurePlaybackWorkspace();
    final bg = await ensureBackgroundPlaybackWorkspace();
    final store = usePlaybackScenarioStore();
    final file = FileItem(
      storageId: 'st1',
      name: 'a.mp4',
      uri: 'Anime/a.mp4',
      path: const ['Anime', 'a.mp4'],
    );
    final entry = PlaybackEntry(
      file: file,
      storageId: 'st1',
      path: 'Anime/a.mp4',
      key: 'st1:Anime/a.mp4',
      occurrenceIndex: 1,
    );

    await bookBackgroundCurrentOccurrence(entry, index: 4);

    final bgState = await store.getState(bg.id);
    expect(bgState?.currentPlaybackOccurrence?.storageId, 'st1');
    expect(bgState?.currentPlaybackOccurrence?.path, 'Anime/a.mp4');
    expect(bgState?.currentPlaybackOccurrence?.occurrenceIndex, 1);
    expect(bgState?.currentVirtualPos, 4);
    expect((await store.getState(fg.id))?.currentPlaybackOccurrence, isNull,
        reason: 'the foreground scenario must not be written');
  });

  test('bootstrap wires the explicit helper into the background store',
      () async {
    await ensurePlaybackWorkspace();
    final bgScenario = await ensureBackgroundPlaybackWorkspace();
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    final file = FileItem(
      storageId: 'st1',
      name: 'b.mp4',
      uri: 'Anime/b.mp4',
      path: const ['Anime', 'b.mp4'],
    );
    bg.set(bg.state.copyWith(
      queue: [file],
      queueWindowStart: 10,
      currentIndex: 0,
    ));

    await bg.debugPersistCurrentOccurrence();

    final state = await usePlaybackScenarioStore().getState(bgScenario.id);
    expect(state?.currentPlaybackOccurrence?.path, 'Anime/b.mp4');
    expect(state?.currentVirtualPos, 10);
  });
}
