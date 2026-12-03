import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_excludes_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_explicit_items_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_sources_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_states_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenarios_dao.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/migration/v55_migration.dart';

/// Schema v55: queue-order preservation + custom head/tail placement.
void main() {
  late AppDatabase db;
  late ScenarioRepository repo;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = ScenarioRepository(
      scenariosDao: ScenariosDao(db),
      sourcesDao: ScenarioSourcesDao(db),
      itemsDao: ScenarioExplicitItemsDao(db),
      excludesDao: ScenarioExcludesDao(db),
      statesDao: ScenarioStatesDao(db),
    );
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  Future<Set<String>> columnsOf(String table) async {
    final rows = await db.customSelect('PRAGMA table_info($table)').get();
    return {for (final row in rows) row.read<String>('name')};
  }

  test('schemaVersion advanced to 55', () {
    expect(db.schemaVersion, greaterThanOrEqualTo(55));
  });

  test('the three v55 columns exist', () async {
    expect(await columnsOf('scenario'), contains('keep_queue_order'));
    expect(await columnsOf('scenario_sources'), contains('placement'));
    expect(await columnsOf('scenario_explicit_items'), contains('placement'));
  });

  test('MigrationV55 is re-entrant (no-op when the columns exist)', () async {
    await MigrationV55(db).run(db.createMigrator());
    expect(await columnsOf('scenario'), contains('keep_queue_order'));
    expect(await columnsOf('scenario_sources'), contains('placement'));
    expect(await columnsOf('scenario_explicit_items'), contains('placement'));
  });

  test('keepQueueOrder defaults ON for a new and an imported scenario',
      () async {
    final created = await repo.createScenario(name: 'Locked');
    expect(created.keepQueueOrder, isTrue);
    expect((await repo.getScenario(created.id))!.keepQueueOrder, isTrue);

    // An older export has no key: the freezed default keeps the new policy.
    expect(Scenario.fromJson(const {'id': 'x', 'name': 'Old'}).keepQueueOrder,
        isTrue);
  });

  test('head/tail placement round-trips on sources and explicit items',
      () async {
    final scenario = await repo.createScenario(name: 'Pinned');
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
      placement: ScenarioPlacement.head,
    );
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'B',
      placement: ScenarioPlacement.tail,
    );
    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
      placement: ScenarioPlacement.tail,
    );

    final sources = await repo.getSources(scenario.id);
    expect(
      {for (final s in sources) s.path: s.placement},
      {'A': ScenarioPlacement.head, 'B': ScenarioPlacement.tail},
    );
    final items = await repo.getExplicitItems(scenario.id);
    expect(items.single.placement, ScenarioPlacement.tail);
  });

  test('re-adding a stored row moves its placement instead of ignoring it',
      () async {
    final scenario = await repo.createScenario(name: 'Move');
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
      placement: ScenarioPlacement.head,
    );
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
      placement: ScenarioPlacement.tail,
    );
    expect((await repo.getSources(scenario.id)).single.placement,
        ScenarioPlacement.tail);

    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
      placement: ScenarioPlacement.head,
    );
    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
      placement: ScenarioPlacement.tail,
    );
    expect((await repo.getExplicitItems(scenario.id)).single.placement,
        ScenarioPlacement.tail);
  });

  test('a middle-band drop unpins, a plain re-add keeps the pin', () async {
    final scenario = await repo.createScenario(name: 'Unpin');

    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
      placement: ScenarioPlacement.head,
    );
    // Any other re-add (a management row add) must not disturb the pin.
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
    );
    expect((await repo.getSources(scenario.id)).single.placement,
        ScenarioPlacement.head);
    // An explicit band choice can move it back to the middle.
    await repo.addSource(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'A',
      updatePlacement: true,
    );
    expect((await repo.getSources(scenario.id)).single.placement, isNull);

    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
      placement: ScenarioPlacement.tail,
    );
    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
    );
    expect((await repo.getExplicitItems(scenario.id)).single.placement,
        ScenarioPlacement.tail);
    await repo.addExplicitItem(
      scenarioId: scenario.id,
      storageId: 'st1',
      path: 'D/a.mp4',
      updatePlacement: true,
    );
    expect((await repo.getExplicitItems(scenario.id)).single.placement, isNull);
  });

  test('a real v54 database gains the three columns with their defaults',
      () async {
    final dir = Directory.systemTemp.createTempSync('iris_v55_upgrade');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/iris_storages.db');

    final v54 = AppDatabase(NativeDatabase(file));
    await v54.customSelect('SELECT 1').get();
    // Non-empty tables: the ADD COLUMN path must backfill existing rows.
    await v54.customInsert(
      'INSERT INTO scenario (id, name) VALUES (?, ?)',
      variables: [
        Variable.withString('v54_scenario'),
        Variable.withString('legacy'),
      ],
    );
    await v54.customInsert(
      'INSERT INTO scenario_sources (scenario_id, storage_id) VALUES (?, ?)',
      variables: [
        Variable.withString('v54_scenario'),
        Variable.withString('st1'),
      ],
    );
    await v54.customInsert(
      'INSERT INTO scenario_explicit_items (scenario_id, storage_id, path) '
      'VALUES (?, ?, ?)',
      variables: [
        Variable.withString('v54_scenario'),
        Variable.withString('st1'),
        Variable.withString('a.mp4'),
      ],
    );
    // Recreate the v54 shape: the three v55 columns do not exist yet.
    await v54.customStatement('ALTER TABLE scenario DROP COLUMN keep_queue_order');
    await v54.customStatement(
        'ALTER TABLE scenario_sources DROP COLUMN placement');
    await v54.customStatement(
        'ALTER TABLE scenario_explicit_items DROP COLUMN placement');
    await v54.customStatement('PRAGMA user_version = 54');
    await v54.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    await upgraded.customSelect('SELECT 1').get();

    final scenario = await upgraded.customSelect(
      'SELECT keep_queue_order FROM scenario WHERE id = ?',
      variables: [Variable.withString('v54_scenario')],
    ).getSingle();
    expect(scenario.read<int>('keep_queue_order'), 1,
        reason: 'an existing scenario must keep its queue order by default');

    final sourceCols =
        (await upgraded.customSelect('PRAGMA table_info(scenario_sources)').get())
            .map((row) => row.read<String>('name'))
            .toSet();
    expect(sourceCols, contains('placement'));
    final source = await upgraded.customSelect(
      'SELECT placement FROM scenario_sources WHERE scenario_id = ?',
      variables: [Variable.withString('v54_scenario')],
    ).getSingle();
    expect(source.read<String?>('placement'), isNull);

    final itemCols = (await upgraded
            .customSelect('PRAGMA table_info(scenario_explicit_items)')
            .get())
        .map((row) => row.read<String>('name'))
        .toSet();
    expect(itemCols, contains('placement'));
    final item = await upgraded.customSelect(
      'SELECT placement FROM scenario_explicit_items WHERE scenario_id = ?',
      variables: [Variable.withString('v54_scenario')],
    ).getSingle();
    expect(item.read<String?>('placement'), isNull);
  });
}
