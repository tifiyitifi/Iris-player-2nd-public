import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/scenario_playback/model/db/adapters/scenario_adapter.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/migration/v57_migration.dart';

import 'helpers/sqlite3_loader.dart';

/// Schema v57: the 副音 source/sync modes on the scenario row (ADR 0033).
///
/// Both columns are nullable and never backfilled: NULL is the product default
/// (tag + foreground mirror, automatic), so an upgraded install keeps its
/// behavior until the user picks another mode.
void main() {
  ensureSqlite3Loaded();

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

  test('schemaVersion advanced to 57', () {
    expect(db.schemaVersion, greaterThanOrEqualTo(57));
  });

  test('a fresh install has both nullable mode columns', () async {
    expect(
      await columnsOf('scenario'),
      containsAll(<String>['background_source_mode', 'background_sync_mode']),
    );
  });

  test('MigrationV57 is re-entrant (no-op on an already migrated database)',
      () async {
    await MigrationV57(db).run(db.createMigrator());
    expect(
      await columnsOf('scenario'),
      containsAll(<String>['background_source_mode', 'background_sync_mode']),
    );
  });

  test('the adapter round-trips both modes and keeps NULL as NULL', () {
    const withModes = Scenario(
      id: 's1',
      name: 's1',
      backgroundSourceMode: BackgroundSourceMode.custom,
      backgroundSyncMode: BackgroundSyncMode.manual,
    );
    final companion = withModes.toCompanion();
    expect(companion.backgroundSourceMode.value, BackgroundSourceMode.custom);
    expect(companion.backgroundSyncMode.value, BackgroundSyncMode.manual);

    const withoutModes = Scenario(id: 's2', name: 's2');
    expect(withoutModes.toCompanion().backgroundSourceMode.value, isNull);
    expect(withoutModes.effectiveBackgroundSourceMode,
        BackgroundSourceMode.tagAndForeground);
    expect(withoutModes.effectiveBackgroundSyncMode,
        BackgroundSyncMode.automatic);
  });

  test(
      'a real v56 database upgrades: the row survives and reads as the '
      'product default', () async {
    final dir = Directory.systemTemp.createTempSync('iris_v57_upgrade');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/iris_storages.db');

    final v56 = AppDatabase(NativeDatabase(file));
    await v56.customSelect('SELECT 1').get();
    await v56.customInsert(
      'INSERT INTO scenario (id, name) VALUES (?, ?)',
      variables: [
        Variable.withString('v56_scenario'),
        Variable.withString('legacy'),
      ],
    );
    // Recreate the v56 shape: neither mode column exists.
    await v56.customStatement(
        'ALTER TABLE scenario DROP COLUMN background_source_mode');
    await v56.customStatement(
        'ALTER TABLE scenario DROP COLUMN background_sync_mode');
    await v56.customStatement('PRAGMA user_version = 56');
    await v56.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    await upgraded.customSelect('SELECT 1').get();

    final row = await upgraded.customSelect(
      'SELECT name, background_source_mode, background_sync_mode '
      'FROM scenario WHERE id = ?',
      variables: [Variable.withString('v56_scenario')],
    ).getSingle();
    expect(row.read<String>('name'), 'legacy');
    expect(row.read<String?>('background_source_mode'), isNull);
    expect(row.read<String?>('background_sync_mode'), isNull);
  });
}
