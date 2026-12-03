import 'package:drift/drift.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/utils/logger.dart';

final _log = AreaKeyLog(LogKeys.legacyDb);

/// Schema v55: queue order preservation + custom head/tail placement.
///
/// - `scenario.keep_queue_order` defaults to TRUE so an override play no longer
///   rewrites the sort/shuffle mode the user picked in the queue. Existing rows
///   are migrated to the same default (the reported "every new batch resets the
///   order" fix).
/// - `scenario_sources.placement` / `scenario_explicit_items.placement` carry
///   the head/tail pinning used only by the custom order mode; NULL keeps the
///   existing middle-of-the-queue behavior.
class MigrationV55 {
  final AppDatabase db;

  MigrationV55(this.db);

  Future<void> run(Migrator m) async {
    try {
      final scenarioCols = await _columnNames('scenario');
      if (scenarioCols == null) return;
      if (!scenarioCols.contains('keep_queue_order')) {
        _log.i('MigrationV55: adding scenario.keep_queue_order');
        await m.addColumn(db.scenariosTable, db.scenariosTable.keepQueueOrder);
      }

      final sourceCols = await _columnNames('scenario_sources');
      if (sourceCols != null && !sourceCols.contains('placement')) {
        _log.i('MigrationV55: adding scenario_sources.placement');
        await m.addColumn(db.scenarioSourcesTable, db.scenarioSourcesTable.placement);
      }

      final itemCols = await _columnNames('scenario_explicit_items');
      if (itemCols != null && !itemCols.contains('placement')) {
        _log.i('MigrationV55: adding scenario_explicit_items.placement');
        await m.addColumn(
            db.scenarioExplicitItemsTable, db.scenarioExplicitItemsTable.placement);
      }
    } catch (e) {
      // Never swallow: a half-applied schema must abort the open so the next
      // launch retries instead of running on a shape the code cannot read.
      _log.e('MigrationV55 failed', e);
      rethrow;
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
