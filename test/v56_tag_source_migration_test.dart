import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/migration/v56_migration.dart';

/// Schema v56: tag-as-source identity (`video_tags.uuid` /
/// `membership_revision`, `scenario_sources.tag_id` / `tag_uuid`) and the two
/// partial unique indexes that replace the legacy table-level UNIQUE.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
  });

  tearDown(() => db.close());

  Future<Set<String>> columnsOf(String table) async {
    final rows = await db.customSelect('PRAGMA table_info($table)').get();
    return {for (final row in rows) row.read<String>('name')};
  }

  Future<Set<String>> indexesOf(String table) async {
    final rows = await db.customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = ?",
      variables: [Variable.withString(table)],
    ).get();
    return {for (final row in rows) row.read<String>('name')};
  }

  test('schemaVersion advanced to 56', () {
    expect(db.schemaVersion, greaterThanOrEqualTo(56));
  });

  test('a fresh install has the tag columns and both partial indexes',
      () async {
    expect(await columnsOf('scenario_sources'),
        containsAll(<String>['tag_id', 'tag_uuid']));
    expect(await columnsOf('video_tags'),
        containsAll(<String>['uuid', 'membership_revision']));
    expect(
      await indexesOf('scenario_sources'),
      containsAll(<String>[
        'idx_scenario_sources_path_unique',
        'idx_scenario_sources_tag_unique',
      ]),
    );
  });

  test('MigrationV56 is re-entrant (no-op on an already migrated database)',
      () async {
    await db.customInsert(
      "INSERT INTO video_tags (id, name) VALUES (1, 'Action')",
    );
    await MigrationV56(db).run(db.createMigrator());
    expect(await columnsOf('scenario_sources'), contains('tag_id'));
    expect(
      (await db
              .customSelect('SELECT uuid FROM video_tags WHERE id = 1')
              .getSingle())
          .read<String?>('uuid'),
      isNotNull,
    );
  });

  test(
      'a real v55 database upgrades: rows survive, uuid is backfilled, '
      'the legacy UNIQUE is gone and the partial indexes enforce their keys',
      () async {
    final dir = Directory.systemTemp.createTempSync('iris_v56_upgrade');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/iris_storages.db');

    final v55 = AppDatabase(NativeDatabase(file));
    await v55.customSelect('SELECT 1').get();
    await v55.customInsert(
      'INSERT INTO scenario (id, name) VALUES (?, ?)',
      variables: [
        Variable.withString('v55_scenario'),
        Variable.withString('legacy'),
      ],
    );
    await v55.customInsert(
      'INSERT INTO scenario_sources (scenario_id, storage_id, path) '
      'VALUES (?, ?, ?)',
      variables: [
        Variable.withString('v55_scenario'),
        Variable.withString('st1'),
        Variable.withString('A'),
      ],
    );
    await v55.customInsert(
      "INSERT INTO video_tags (id, name) VALUES (7, 'Action')",
    );

    // Recreate the v55 shape: no v56 columns, no partial indexes, and the
    // legacy table-level UNIQUE(scenario_id, storage_id, path) put back.
    await v55.customStatement(
        'DROP INDEX IF EXISTS idx_scenario_sources_path_unique');
    await v55.customStatement(
        'DROP INDEX IF EXISTS idx_scenario_sources_tag_unique');
    await v55.customStatement(
        'ALTER TABLE scenario_sources DROP COLUMN tag_id');
    await v55.customStatement(
        'ALTER TABLE scenario_sources DROP COLUMN tag_uuid');
    await v55.customStatement('CREATE TABLE scenario_sources_v55 ('
        'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
        'scenario_id TEXT NOT NULL, '
        'storage_id TEXT NOT NULL, '
        "path TEXT NOT NULL DEFAULT '', "
        'recursive INTEGER NOT NULL DEFAULT 0, '
        'source_kind TEXT, '
        'sort_order INTEGER NOT NULL DEFAULT 0, '
        'placement TEXT, '
        'created_at INTEGER, '
        'UNIQUE(scenario_id, storage_id, path))');
    await v55.customStatement(
        'INSERT INTO scenario_sources_v55 (id, scenario_id, storage_id, path, '
        'recursive, source_kind, sort_order, placement, created_at) '
        'SELECT id, scenario_id, storage_id, path, recursive, source_kind, '
        'sort_order, placement, created_at FROM scenario_sources');
    await v55.customStatement('DROP TABLE scenario_sources');
    await v55.customStatement(
        'ALTER TABLE scenario_sources_v55 RENAME TO scenario_sources');
    await v55.customStatement(
        'ALTER TABLE video_tags DROP COLUMN membership_revision');
    await v55.customStatement('ALTER TABLE video_tags DROP COLUMN uuid');
    await v55.customStatement('PRAGMA user_version = 55');
    await v55.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    await upgraded.customSelect('SELECT 1').get();

    // The pre-existing path row survives the table rebuild.
    final source = await upgraded.customSelect(
      'SELECT storage_id, path FROM scenario_sources WHERE scenario_id = ?',
      variables: [Variable.withString('v55_scenario')],
    ).getSingle();
    expect(source.read<String>('storage_id'), 'st1');
    expect(source.read<String>('path'), 'A');

    // Every existing tag got a portable uuid; the counter starts at 0.
    final tag = await upgraded
        .customSelect('SELECT uuid, membership_revision FROM video_tags')
        .getSingle();
    expect(tag.read<String?>('uuid'), isNotNull);
    expect(tag.read<String?>('uuid'), isNotEmpty);
    expect(tag.read<int>('membership_revision'), 0);

    // The legacy table-level UNIQUE is gone: two TAG rows for the same
    // scenario share ('', '') and differ only by tag id. Under v55 the second
    // insert would violate UNIQUE(scenario_id, storage_id, path).
    await upgraded.customInsert(
      'INSERT INTO scenario_sources (scenario_id, storage_id, path, tag_id) '
      'VALUES (?, ?, ?, ?)',
      variables: [
        Variable.withString('v55_scenario'),
        Variable.withString(''),
        Variable.withString(''),
        Variable.withInt(7),
      ],
    );
    await upgraded.customInsert(
      'INSERT INTO scenario_sources (scenario_id, storage_id, path, tag_id) '
      'VALUES (?, ?, ?, ?)',
      variables: [
        Variable.withString('v55_scenario'),
        Variable.withString(''),
        Variable.withString(''),
        Variable.withInt(8),
      ],
    );

    // ... while the two partial indexes still enforce their own keys.
    await expectLater(
      upgraded.customInsert(
        'INSERT INTO scenario_sources (scenario_id, storage_id, path) '
        'VALUES (?, ?, ?)',
        variables: [
          Variable.withString('v55_scenario'),
          Variable.withString('st1'),
          Variable.withString('A'),
        ],
      ),
      throwsA(anything),
      reason: 'a duplicate path row is still rejected',
    );
    await expectLater(
      upgraded.customInsert(
        'INSERT INTO scenario_sources (scenario_id, storage_id, path, tag_id) '
        'VALUES (?, ?, ?, ?)',
        variables: [
          Variable.withString('v55_scenario'),
          Variable.withString(''),
          Variable.withString(''),
          Variable.withInt(7),
        ],
      ),
      throwsA(anything),
      reason: 'the same tag cannot be added twice to one scenario',
    );
  });
}
