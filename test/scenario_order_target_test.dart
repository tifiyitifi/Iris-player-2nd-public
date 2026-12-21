import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/foreground_queue_binding.dart';
import 'package:iris/features/scenario_playback/view/queue/paged_scenario_media_data_source.dart';
import 'package:iris/features/scenario_playback/view/sort/scenario_order_choice.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/features/tag_play/store/use_tag_play_store.dart';

import 'helpers/sqlite3_loader.dart';

/// The shared queue menu must decide from the ADDRESSED scenario. The
/// foreground's active scenario is a different queue with its own order.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;
  late PlaybackScenarioStore store;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await DbModule.scenarioRepo.ensureSystemPlayingScenario();
    store = usePlaybackScenarioStore();
    await store.initialized;
    await store.ensureReady();
    usePlayQueueStore();
    await usePlayQueueStore().initialized;
    useAppStore();
    await useAppStore().initialized;
    useStorageStore();
    await useStorageStore().initialized;
    useAppIdentityStore();
    useTagPlayStore();
  });

  tearDownAll(() async {
    await db.close();
  });

  PagedScenarioMediaDataSource backgroundSource(String bgId) {
    // Deliberately not disposed here: the constructor kicks an async page
    // fetch; disposing at tear-down would race it.
    return PagedScenarioMediaDataSource(
      scenarioId: bgId,
      target: ScenarioSurfaceTarget.background,
      binding: ForegroundQueueBinding(scenarioId: bgId),
    );
  }

  test('a shuffled choice follows the addressed scenario state', () async {
    final fg = await store.ensureSystemPlayingScenario();
    final bg = await store.ensureBackgroundWorkspace();
    await store.setActiveScenario(fg.id);
    // Foreground sequential; 副音 already shuffled (direction asc).
    await store.setSortFor(fg.id, ScenarioSortField.name, SortDirection.asc);
    await store.toggleShuffleFor(bg.id);
    expect((await store.getScenario(bg.id))!.order, PlaybackOrder.shuffled);
    expect((await store.getScenario(bg.id))!.sortDirection, SortDirection.asc);

    await backgroundSource(bg.id)
        .debugApplyOrderChoice(ScenarioOrderChoice.shuffled);

    final after = await store.getScenario(bg.id);
    expect(after!.order, PlaybackOrder.shuffled,
        reason: 'the addressed scenario was already shuffled: the click flips '
            'its direction, it must not turn shuffle OFF because the '
            'foreground is sequential');
    expect(after.sortDirection, SortDirection.desc);
    expect((await store.getScenario(fg.id))!.order, PlaybackOrder.sequential,
        reason: 'the foreground scenario must not be touched');
  });

  test('a concrete sort field reads the addressed scenario current field',
      () async {
    final fg = await store.ensureSystemPlayingScenario();
    final bg = await store.ensureBackgroundWorkspace();
    await store.setActiveScenario(fg.id);
    // Foreground: size descending; 副音: modified ascending.
    await store.setSortFor(
        fg.id, ScenarioSortField.sizeInBytes, SortDirection.desc);
    await store.setSortFor(
        bg.id, ScenarioSortField.modifiedAt, SortDirection.asc);

    await backgroundSource(bg.id)
        .debugApplyOrderChoice(ScenarioOrderChoice.sizeInBytes);

    final after = await store.getScenario(bg.id);
    expect(after!.sortField, ScenarioSortField.sizeInBytes);
    expect(after.sortDirection, SortDirection.desc,
        reason: 'size is a NEW field for the 副音 (it was modifiedAt), so it '
            'takes its natural direction — the foreground already sorting by '
            'size must not flip it to ascending');
    final fgAfter = await store.getScenario(fg.id);
    expect(fgAfter!.sortField, ScenarioSortField.sizeInBytes);
    expect(fgAfter.sortDirection, SortDirection.desc);
  });
}
