import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/browser/background_queue_binding.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';

import 'helpers/sqlite3_loader.dart';

/// Changing the 副音 scenario's order through the shared queue surface must
/// reload the runtime WINDOW too — not just the cached shuffle mirror.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;
  final names = ['a.mp4', 'b.mp4', 'c.mp4'];

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await DbModule.scenarioRepo.ensureSystemPlayingScenario();
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    await usePlaybackScenarioStore().ensureReady();
    usePlayQueueStore();
    await usePlayQueueStore().initialized;
    useAppStore();
    await useAppStore().initialized;
    useStorageStore();
    await useStorageStore().initialized;
    useAppIdentityStore();
    useBackgroundPlaybackStore();

    for (final n in names) {
      await DbModule.mediaNodesDao.insertNode(MediaNode.file(
        id: 's1:Anime/$n',
        storageId: 's1',
        path: ['Anime', n],
        name: n,
        mediaType: MediaType.video,
      ));
    }
    final tags = await DbModule.tagPlayRepo.ensureReservedTags();
    final tagId = tags
        .firstWhere(
            (t) => t.systemKind == TagSystemKind.backgroundVoiceCandidate)
        .id;
    for (final n in names) {
      await DbModule.tagPlayRepo
          .addMember(tagId: tagId, storageId: 's1', pathSegments: ['Anime', n]);
    }
    // Explicit sync event: the queue resolve itself never writes sources
    // (ADR 0042).
    await ensureBackgroundPlaybackWorkspace();
    await syncBackgroundWorkspaceSources();
  });

  tearDownAll(() async {
    await db.close();
  });

  test('a surface order change reloads the runtime window keeping the file',
      () async {
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(enabled: false));
    final scenarios = usePlaybackScenarioStore();
    final bgId = (await ensureBackgroundPlaybackWorkspace()).id;
    // The default order is name ascending: a, b, c.
    final window = await BackgroundScenarioPool.shared.window();
    expect(window.files.map((f) => f.name).toList(), names);
    await bg.enableWithQueue(window.files, window: window, autoplay: false);
    final currentBefore = bg.currentFile!.name;

    // The shared surface flips the order to name descending (c, b, a).
    await scenarios.setSortFor(
        bgId, ScenarioSortField.name, SortDirection.desc);
    final binding = BackgroundQueueBinding(scenarioId: bgId);
    addTearDown(binding.dispose);
    await binding.onSurfaceOrderChanged();

    expect(
        bg.state.queue.map((f) => f.name).toList(), ['c.mp4', 'b.mp4', 'a.mp4'],
        reason: 'the runtime window must follow the scenario order change');
    expect(bg.currentFile!.name, currentBefore,
        reason: 'the playing file stays current across the reorder');
    expect(bg.state.currentIndex, 2,
        reason: 'a.mp4 now sits at the global index 2 of the three rows');
  });

  test('the shuffle mirror follows the addressed scenario on a surface change',
      () async {
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    final scenarios = usePlaybackScenarioStore();
    final bgId = (await ensureBackgroundPlaybackWorkspace()).id;
    await scenarios.toggleShuffleFor(bgId);
    final seed = (await scenarios.getState(bgId))!.shuffleSeed;
    expect(seed, isNotNull);

    final binding = BackgroundQueueBinding(scenarioId: bgId);
    addTearDown(binding.dispose);
    await binding.onSurfaceOrderChanged();

    expect(bg.state.shuffle, isTrue);
    expect(bg.state.shuffleSeed, seed);
  });
}
