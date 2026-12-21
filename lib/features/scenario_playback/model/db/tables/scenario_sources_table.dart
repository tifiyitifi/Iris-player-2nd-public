import 'package:drift/drift.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';

/// A Scenario-owned bulk media producer (C4). NOT a global MediaSource.
///
/// It must never modify global media sources and never trigger filesystem
/// scanning directly — it only references where media comes from.
class ScenarioSourcesTable extends Table {
  @override
  String get tableName => 'scenario_sources';

  IntColumn get id => integer().autoIncrement()();

  TextColumn get scenarioId => text()();

  TextColumn get storageId => text()();

  /// Path relative to the storage root. Empty string = entire storage.
  TextColumn get path => text().withDefault(const Constant(''))();

  BoolColumn get recursive => boolean().withDefault(const Constant(false))();

  TextColumn get sourceKind => textEnum<ScenarioSourceKind>().nullable()();

  /// Insertion timeline within the scenario (A4): max+1, never reused.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Head/tail pinning used only by the custom order mode; NULL = middle.
  TextColumn get placement => textEnum<ScenarioPlacement>().nullable()();

  /// Tag identity for the `tagMembers` source kind. Path sources leave both
  /// NULL. [tagUuid] is the portable identity; [tagId] is the local cache.
  IntColumn get tagId => integer().nullable()();

  TextColumn get tagUuid => text().nullable()();

  DateTimeColumn get createdAt => dateTime().nullable()();

  // No table-level UNIQUE here: path sources and tag sources have different
  // business keys. v56 recreates the table and installs two partial unique
  // indexes (path rows: scenario+storage+path; tag rows: scenario+tag_id).
}
