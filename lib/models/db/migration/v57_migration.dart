import 'package:drift/drift.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/utils/logger.dart';

final _log = AreaKeyLog(LogKeys.legacyDb);

/// Schema v57: 副音 source/sync modes (ADR 0033).
///
/// Two nullable text columns on `scenario`:
/// - `background_source_mode` (tagOnly / tagAndForeground / foregroundOnly /
///   custom),
/// - `background_sync_mode` (automatic / manual).
///
/// NULL means the product default (tag + foreground mirror, automatic), so no
/// backfill is needed and an existing install keeps today's behavior.
///
/// Re-runnable: a column is added only when it is missing.
class MigrationV57 {
  final AppDatabase db;

  MigrationV57(this.db);

  Future<void> run(Migrator m) async {
    try {
      final cols = await _columnNames('scenario');
      if (cols == null) return;
      if (!cols.contains('background_source_mode')) {
        _log.i('MigrationV57: adding scenario.background_source_mode');
        await m.addColumn(
            db.scenariosTable, db.scenariosTable.backgroundSourceMode);
      }
      if (!cols.contains('background_sync_mode')) {
        _log.i('MigrationV57: adding scenario.background_sync_mode');
        await m.addColumn(
            db.scenariosTable, db.scenariosTable.backgroundSyncMode);
      }
      _log.i('MigrationV57: 副音 source modes ready');
    } catch (e) {
      // A half-applied schema must abort the open so the next launch retries.
      _log.e('MigrationV57 failed', e);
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
