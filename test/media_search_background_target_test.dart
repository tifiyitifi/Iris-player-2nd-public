import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/search/data_source/media_search_data_source.dart';
import 'package:iris/features/media_library/search/model/search_context.dart';
import 'package:iris/features/media_library/search/model/search_scope.dart';
import 'package:iris/features/media_library/search/store/search_browser_store.dart';
import 'package:iris/features/media_library/view/content/store/use_media_lib_content_store.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/coordinator/scenario_browser_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';

/// A search opened from the 副音 panel belongs to that playback instance: its
/// return slot, parked session and offered actions must never touch the
/// foreground's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    DbModule.init(db);
    useMediaLibContentStore();
    await useMediaLibContentStore().initialized;
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
  });

  tearDownAll(() => db.close());

  setUp(() {
    useSearchBrowserStore().destroySession();
    useSearchBrowserStore().clearAll();
    final browser = useScenarioBrowserStore();
    browser
      ..setQueueOverrideMode(ScenarioBrowserMode.queue,
          ScenarioSurfaceTarget.foreground)
      ..setQueueOverrideMode(ScenarioBrowserMode.queue,
          ScenarioSurfaceTarget.background);
  });

  MediaSearchDataSource source({
    required ScenarioSurfaceTarget target,
  }) =>
      MediaSearchDataSource(
        searchContext: const SearchContext(
          entryContext: SearchEntryContext.scenarioQueue,
          scenarioId: 'bg',
          sources: [],
          explicitItems: [],
        ),
        queueOverride: true,
        target: target,
      );

  test('back returns to the addressed override slot only', () {
    final browser = useScenarioBrowserStore();
    browser
      ..setQueueOverrideMode(ScenarioBrowserMode.search,
          ScenarioSurfaceTarget.foreground)
      ..setQueueOverrideMode(ScenarioBrowserMode.search,
          ScenarioSurfaceTarget.background);
    useSearchBrowserStore().setScenarioQueueEntry(
      context: const SearchContext(
        entryContext: SearchEntryContext.scenarioQueue,
        scenarioId: 'bg',
      ),
    );

    source(target: ScenarioSurfaceTarget.background).destroySearch();

    expect(browser.queueOverrideMode(ScenarioSurfaceTarget.background),
        ScenarioBrowserMode.queue);
    expect(browser.queueOverrideMode(ScenarioSurfaceTarget.foreground),
        ScenarioBrowserMode.search,
        reason: 'the 副音 search must not move the foreground panel');
  });

  test('a parked session is only resumed by its own target', () {
    final store = useSearchBrowserStore();
    final bg = source(target: ScenarioSurfaceTarget.background);
    store.parkSession(bg);

    expect(store.takeParkedSession(target: ScenarioSurfaceTarget.foreground),
        isNull,
        reason: 'a foreground search must not resume the 副音 one');

    final bg2 = source(target: ScenarioSurfaceTarget.background);
    store.parkSession(bg2);
    expect(store.takeParkedSession(target: ScenarioSurfaceTarget.background),
        same(bg2));
  });

  test('a background search offers no foreground selection', () {
    expect(source(target: ScenarioSurfaceTarget.background).supportsSelection,
        isFalse);
    expect(source(target: ScenarioSurfaceTarget.foreground).supportsSelection,
        isTrue);
  });
}
