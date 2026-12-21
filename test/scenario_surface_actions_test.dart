import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_exclude_rule.dart';
import 'package:iris/features/scenario_playback/model/enum/exclude_lifetime.dart';
import 'package:iris/features/scenario_playback/model/enum/exclude_rule_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/exclude_scope.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';

/// The id-explicit scenario actions: a surface that shows a NON-active
/// scenario (the 副音 queue, the dock) must write that scenario, never the
/// foreground's active one.
void main() {
  late AppDatabase db;
  late PlaybackScenarioStore store;
  late String fgId;
  late String bgId;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    store = usePlaybackScenarioStore();
    await store.initialized;
  });

  setUp(() async {
    fgId = (await store.ensureSystemPlayingScenario()).id;
    bgId = (await store.ensureBackgroundWorkspace()).id;
    await store.setActiveScenario(fgId);
  });

  tearDownAll(() async {
    await db.close();
  });

  test('setSortFor writes the addressed scenario, not the active one',
      () async {
    await store.setSortFor(
      bgId,
      ScenarioSortField.sizeInBytes,
      SortDirection.desc,
    );

    final bg = await store.getScenario(bgId);
    final fg = await store.getScenario(fgId);
    expect(bg!.sortField, ScenarioSortField.sizeInBytes);
    expect(bg.sortDirection, SortDirection.desc);
    expect(fg!.sortField, isNot(ScenarioSortField.sizeInBytes),
        reason: 'the active foreground scenario must be untouched');
  });

  test('addExcludeRuleFor writes the rule to the addressed scenario',
      () async {
    await store.addExcludeRuleFor(
      bgId,
      const ScenarioExcludeRule(
        id: 0,
        scenarioId: '',
        scope: ExcludeScope.scenario,
        lifetime: ExcludeLifetime.temporary,
        kind: ExcludeRuleKind.media,
        storageId: 'st1',
        path: 'a/b.mp4',
      ),
    );

    expect(await store.getExcludeRules(bgId), hasLength(1));
    expect(await store.getExcludeRules(fgId), isEmpty);
  });

  test('shuffleRefreshFor shuffles the addressed scenario only', () async {
    await store.shuffleRefreshFor(bgId);

    expect((await store.getScenario(bgId))!.order, PlaybackOrder.shuffled);
    expect((await store.getScenario(fgId))!.order,
        isNot(PlaybackOrder.shuffled));

    // Toggling back is the addressed scenario's own round trip.
    await store.toggleShuffleFor(bgId);
    expect((await store.getScenario(bgId))!.order, PlaybackOrder.sequential);
  });

  test('the active-scenario wrappers keep their meaning', () async {
    await store.setSortFor(
      bgId,
      ScenarioSortField.durationMs,
      SortDirection.desc,
    );
    // The wrapper still writes the ACTIVE foreground scenario.
    await store.setSourceInternalFirst(true);
    expect((await store.getScenario(fgId))!.sourceInternalFirst, isTrue);
    expect((await store.getScenario(bgId))!.sourceInternalFirst, isFalse);
  });
}
