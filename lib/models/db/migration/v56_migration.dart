import 'package:drift/drift.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/utils/logger.dart';
import 'package:uuid/uuid.dart';

final _log = AreaKeyLog(LogKeys.legacyDb);

/// Schema v56: tag-as-source + portable tag identity.
///
/// - `video_tags.uuid` and `video_tags.membership_revision` are added; every
///   existing tag gets a uuid, and the revision starts at 0.
/// - `scenario_sources` gains `tag_id` / `tag_uuid`. The old table-level
///   `UNIQUE(scenario_id, storage_id, path)` cannot coexist with tag sources
///   (their business key is the tag, and their path is empty), so the table is
///   recreated without it.
/// - Two partial unique indexes replace it: path rows key on
///   `(scenario_id, storage_id, path)`, tag rows on `(scenario_id, tag_id)`.
///
/// Re-runnable: columns are added only when missing, indexes use
/// `IF NOT EXISTS`, and the uuid backfill only touches NULL rows.
class MigrationV56 {
  final AppDatabase db;

  MigrationV56(this.db);

  Future<void> run(Migrator m) async {
    try {
      final sourceCols = await _columnNames('scenario_sources');
      if (sourceCols != null) {
        if (!sourceCols.contains('tag_id')) {
          _log.i('MigrationV56: adding scenario_sources.tag_id');
          await m.addColumn(
              db.scenarioSourcesTable, db.scenarioSourcesTable.tagId);
        }
        if (!sourceCols.contains('tag_uuid')) {
          _log.i('MigrationV56: adding scenario_sources.tag_uuid');
          await m.addColumn(
              db.scenarioSourcesTable, db.scenarioSourcesTable.tagUuid);
        }
        // Drop the legacy table-level UNIQUE. alterTable recreates the table
        // from the CURRENT definition (which has no custom constraints) and
        // copies every matching column.
        _log.i('MigrationV56: recreating scenario_sources without legacy UNIQUE');
        // ignore: experimental_member_use - the documented table-rebuild API.
        await m.alterTable(TableMigration(db.scenarioSourcesTable));
        await createIndexes(db);
      }

      final tagCols = await _columnNames('video_tags');
      if (tagCols != null) {
        if (!tagCols.contains('uuid')) {
          _log.i('MigrationV56: adding video_tags.uuid');
          await m.addColumn(db.videoTagsTable, db.videoTagsTable.uuid);
        }
        if (!tagCols.contains('membership_revision')) {
          _log.i('MigrationV56: adding video_tags.membership_revision');
          await m.addColumn(
              db.videoTagsTable, db.videoTagsTable.membershipRevision);
        }
      }

      if (tagCols != null) await _backfillTagUuids();
      _log.i('MigrationV56: tag-source schema ready');
    } catch (e) {
      // A half-applied schema must abort the open so the next launch retries.
      _log.e('MigrationV56 failed', e);
      rethrow;
    }
  }

  /// Installs the two partial business-key indexes. Used by both the upgrade
  /// path and a fresh `onCreate` (where the table is created from the current
  /// definition).
  static Future<void> createIndexes(AppDatabase db) async {
    await db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_scenario_sources_path_unique '
      'ON scenario_sources(scenario_id, storage_id, path) '
      'WHERE tag_id IS NULL',
    );
    await db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_scenario_sources_tag_unique '
      'ON scenario_sources(scenario_id, tag_id) '
      'WHERE tag_id IS NOT NULL',
    );
  }

  Future<void> _backfillTagUuids() async {
    final rows = await db.customSelect(
      "SELECT id FROM video_tags WHERE uuid IS NULL OR uuid = ''",
    ).get();
    for (final row in rows) {
      await db.customStatement(
        'UPDATE video_tags SET uuid = ? WHERE id = ?',
        [Uuid().v4(), row.read<int>('id')],
      );
    }
    if (rows.isNotEmpty) {
      _log.i('MigrationV56: backfilled ${rows.length} tag uuid(s)');
    }
  }

  Future<Set<String>?> _columnNames(String table) async {
    final tables = await db.customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: <Variable>[Variable.withString(table)],
    ).get();
    if (tables.isEmpty) return null;
    final rows = await db.customSelect('PRAGMA table_info($table)').get();
    return rows.map((row) => row.read<String>('name')).toSet();
  }
}
