import 'package:drift/drift.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/scenario_playback/model/enum/duplicate_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;

/// A Scenario row: Definition + definition-level config (D1).
///
/// Exactly one row has type = 'systemPlaying' (C2/A1). version is NULL for that
/// row (E4).
class ScenariosTable extends Table {
  @override
  String get tableName => 'scenario';

  TextColumn get id => text()();

  TextColumn get name => text()();

  TextColumn get description => text().nullable()();

  /// 'systemPlaying' | 'userSaved'. Nullable in DB; adapters default.
  TextColumn get type => textEnum<ScenarioKind>().nullable()();

  /// NULL for systemPlaying, >= 0 for userSaved (E4).
  IntColumn get version => integer().nullable()();

  // ── Definition config (D1), moved from the old states table ──

  TextColumn get sortField => textEnum<ScenarioSortField>().nullable()();

  TextColumn get sortDirection => textEnum<SortDirection>().nullable()();

  /// The captured queue-generation rule at first population (see Scenario).
  TextColumn get originalSortField =>
      textEnum<ScenarioSortField>().nullable()();

  /// Shuffle configuration (preference). Seed lives in scenario_state.
  TextColumn get order => textEnum<PlaybackOrder>().nullable()();

  TextColumn get duplicatePolicy => textEnum<DuplicatePolicy>().nullable()();

  TextColumn get repeatMode => textEnum<Repeat>().nullable()();

  /// 副音 source-maintenance mode (ADR 0033). Null = the product default
  /// (reserved tag + foreground mirror). Only meaningful on background rows.
  TextColumn get backgroundSourceMode =>
      textEnum<BackgroundSourceMode>().nullable()();

  /// 副音 sync cadence (ADR 0033). Null = automatic.
  TextColumn get backgroundSyncMode =>
      textEnum<BackgroundSyncMode>().nullable()();

  /// True when the queue groups by source and sorts each source by
  /// (parentPath, sortField, name). Defaults to false (D5/D6); every writer sets
  /// the value explicitly, so the SQL default is only a fresh-install fallback.
  BoolColumn get sourceInternalFirst =>
      boolean().withDefault(const Constant(false))();

  /// True when override-style population keeps this scenario's sort / shuffle
  /// mode instead of adopting the source view's sort. Defaults ON (v55): a new
  /// batch must not silently reset the order the user chose in the queue.
  BoolColumn get keepQueueOrder =>
      boolean().withDefault(const Constant(true))();

  DateTimeColumn get createdAt => dateTime().nullable()();

  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
