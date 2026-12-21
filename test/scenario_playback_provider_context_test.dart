import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/playback/playback_feed.dart';
import 'package:iris/features/scenario_playback/playback/playback_position_signal.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/features/scenario_playback/playback/scenario_playback_provider.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/virtual_media/model/domain/vm_rule.dart';
import 'package:iris/features/virtual_media/model/enum/vm_enums.dart';
import 'package:iris/features/virtual_media/playback/vm_playback_controller.dart';
import 'package:iris/features/virtual_media/service/vm_overlay_service.dart';
import 'package:iris/features/virtual_media/store/vm_playback_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';

/// C1 of the 副音/scenario unification: the provider must be parameterizable by
/// playback CONTEXT (which scenario it books, where it feeds, which position
/// signal it publishes to, whether it may open VM sessions) without changing
/// the foreground's behaviour. The foreground constructor keeps every default.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;
  late PlaybackScenarioStore store;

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
      'vm_rules',
      'virtual_media_states',
      'vm_progress',
      'scenario_queue_builds',
      'scenario_shared_index',
      'media_orders',
    ]) {
      await db.customStatement('DELETE FROM $t');
    }
    useAppStore().set(useAppStore().state.copyWith(
          useMetadataSettings: true,
          useLegacyStoragePersistence: false,
          useScenarioDrivenPlayback: true,
        ));
    await usePlayQueueStore().clear();
    useVmPlaybackStore().replace(const VmPlaybackState());
    VirtualMediaService.instance.invalidate();
    PlaybackPositionSignal.instance.clear();
    store = PlaybackScenarioStore();
    await store.initialized;
  });

  tearDown(() async {
    await VirtualMediaController.instance.stop().catchError((_) {});
    useVmPlaybackStore().replace(const VmPlaybackState());
    await store.dispose();
    PlaybackPositionSignal.instance.clear();
  });

  Future<void> seedFile(String storageId, String path) async {
    final segments = path.split('/');
    await DbModule.mediaNodesDao.insertNode(MediaNode.file(
      id: 'f:$storageId:$path',
      storageId: storageId,
      path: segments,
      parentPath:
          segments.length <= 1 ? null : segments.sublist(0, segments.length - 1).join('/'),
      name: segments.last,
      mediaType: MediaType.video,
      durationMs: 60000,
    ));
  }

  Future<String> seedScenario(String name, String dir, {int count = 3}) async {
    for (var i = 0; i < count; i++) {
      await seedFile('st1', '$dir/e$i.mp4');
    }
    final id = (await store.createScenario(name)).id;
    await DbModule.scenarioRepo.addSource(
        scenarioId: id, storageId: 'st1', path: dir, recursive: false);
    return id;
  }

  test('a provider books the scenario it was given, not the active one',
      () async {
    final fg = await seedScenario('fg', 'A');
    final bg = await seedScenario('bg', 'B');
    await store.setActiveScenario(fg);

    final provider = ScenarioPlaybackProvider(
      store: store,
      scenarioId: () => bg,
      feed: _RecordingFeed(),
    );
    final entry = await provider.itemAt(0);
    expect(entry, isNotNull, reason: 'the bg scenario must resolve its own row');

    await provider.advanceTo(entry!, index: 0, autoplay: false);

    final bgState = await store.getState(bg);
    expect(bgState?.currentPlaybackOccurrence?.path, entry.path,
        reason: 'the given scenario is the one that gets booked');
    expect((await store.getState(fg))?.currentPlaybackOccurrence, isNull,
        reason: 'the active foreground scenario must not be touched');
  });

  test('a provider with vm sessions off never starts a virtual session',
      () async {
    final id = await seedScenario('vm', 'root', count: 2);
    await store.setActiveScenario(id);
    await DbModule.virtualMediaRepo.saveRule(_rootRule());
    VirtualMediaService.instance.invalidate();

    final feed = _RecordingFeed();
    final provider = ScenarioPlaybackProvider(
      store: store,
      scenarioId: () => id,
      feed: feed,
      vmSessions: false,
    );
    final entry = await provider.itemAt(0);
    expect(entry, isNotNull);

    await provider.advanceEntry(entry!);

    expect(VirtualMediaController.instance.state.item, isNull,
        reason: 'the bg provider must never open a VM session (VM-2)');
    expect(feed.entries.single.key, entry.key,
        reason: 'the file is fed as an ordinary single-file entry');

    // Control: the same entry DOES start a session when sessions are allowed,
    // so the assertion above is about the seam, not a broken fixture.
    final onProvider = ScenarioPlaybackProvider(
      store: store,
      scenarioId: () => id,
      feed: _RecordingFeed(),
    );
    await onProvider.advanceEntry(entry);
    expect(VirtualMediaController.instance.state.item, isNotNull,
        reason: 'fixture: the rule covers the file and the group is feasible');
  });

  test('the feed sink receives the entry instead of the play queue', () async {
    final id = await seedScenario('fg', 'A');
    await store.setActiveScenario(id);

    final feed = _RecordingFeed();
    final provider = ScenarioPlaybackProvider(store: store, feed: feed);
    final entry = await provider.itemAt(0);
    expect(entry, isNotNull);

    await provider.advanceEntry(entry!);

    expect(feed.entries.single.key, entry.key);
    expect(feed.autoplayCalls, 1);
    expect(usePlayQueueStore().state.playQueue, isEmpty,
        reason: 'the injected sink replaces the foreground queue feed');
  });

  test('booking publishes a position without feeding the sink', () async {
    final id = await seedScenario('fg', 'A');
    await store.setActiveScenario(id);

    final feed = _RecordingFeed();
    final signal = PlaybackPositionSignal();
    final provider = ScenarioPlaybackProvider(
        store: store, feed: feed, position: signal);
    final entry = await provider.itemAt(1);
    expect(entry, isNotNull);

    await provider.bookCurrent(entry!, index: 1);

    expect(signal.position.value, (index: 1, count: 3),
        reason: 'the position is published');
    expect(feed.entries, isEmpty,
        reason: 'the runtime already owns the engine; only the scenario '
            'position is delegated');
    expect((await store.getState(id))?.currentPlaybackOccurrence?.path,
        entry.path);
  });

  test('each provider publishes into its own position signal', () async {
    final id = await seedScenario('fg', 'A');
    await store.setActiveScenario(id);

    final fgSignal = PlaybackPositionSignal();
    final bgSignal = PlaybackPositionSignal();
    final fg = ScenarioPlaybackProvider(
        store: store, position: fgSignal, feed: _RecordingFeed());
    final bg = ScenarioPlaybackProvider(
        store: store, position: bgSignal, feed: _RecordingFeed());

    final entry = await fg.itemAt(1);
    expect(entry, isNotNull);
    await fg.advanceTo(entry!, index: 1, autoplay: false);

    expect(fgSignal.position.value, (index: 1, count: 3));
    expect(bgSignal.position.value, isNull,
        reason: 'a background provider must not overwrite the foreground bar');

    final bgEntry = await bg.itemAt(0);
    expect(bgEntry, isNotNull);
    await bg.advanceTo(bgEntry!, index: 0, autoplay: false);

    expect(bgSignal.position.value, (index: 0, count: 3));
    expect(fgSignal.position.value, (index: 1, count: 3),
        reason: 'the foreground signal keeps its own context');
  });
}

VirtualMediaRule _rootRule() => VirtualMediaRule(
      id: 'r1',
      name: 'R',
      matchMode: VmMatchMode.specifiedDirRecursive,
      paths: const ['root'],
      boundary: VmBoundaryMode.sameDirOnly,
      sortField: VmSortField.fileName,
      sortDir: SortDirection.asc,
      useDurationCap: false,
      maxDurationMinutes: 90,
      useCountCap: false,
      maxItemCount: 30,
      useExcludeOverlong: false,
      skipSingleSegment: false,
      titleTags: const [VmTitleTag.dirName, VmTitleTag.seq],
      enabled: true,
    );

class _RecordingFeed implements PlaybackFeed {
  final List<PlaybackEntry> entries = [];
  final List<bool> feedAutoplay = [];
  int autoplayCalls = 0;

  @override
  Future<void> autoplay() async {
    autoplayCalls++;
  }

  @override
  Future<void> feed(PlaybackEntry entry, {bool autoplay = true}) async {
    entries.add(entry);
    feedAutoplay.add(autoplay);
  }
}
