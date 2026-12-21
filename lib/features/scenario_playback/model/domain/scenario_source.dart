import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';

part 'scenario_source.freezed.dart';
part 'scenario_source.g.dart';

/// A bulk media producer owned by exactly one [Scenario] (C4).
///
/// It is intentionally NOT a global [MediaSource] object and NOT an explicit
/// item: it produces media in bulk from (storageId, path). Explicit picks are
/// modeled separately in [ScenarioExplicitItem].
///
/// A tag membership is NOT a source kind — it is a VIEW over a scenario (see
/// `TagViewResolver`), used by both the foreground tag play and 副音. This kept
/// only the path-based producers.
@freezed
abstract class ScenarioSource with _$ScenarioSource {
  const factory ScenarioSource({
    required int id,
    required String scenarioId,
    required String storageId,
    /// Path relative to the storage root. Empty string = entire storage.
    required String path,
    @Default(false) bool recursive,
    @Default(ScenarioSourceKind.folder) ScenarioSourceKind sourceKind,

    /// Tag identity for [ScenarioSourceKind.tagMembers] (local autoincrement).
    int? tagId,

    /// Stable cross-import tag identity. Scenario sources reference this, not
    /// [tagId], so an export/import on another database still resolves.
    String? tagUuid,

    /// Display name for the source manager / queue (not persisted).
    @JsonKey(includeFromJson: false, includeToJson: false) String? tagName,

    /// Insertion timeline within the scenario (A4): max+1, never reused.
    @Default(0) int sortOrder,

    /// Head/tail pinning used only by the custom order mode; null = the
    /// ordinary middle block.
    ScenarioPlacement? placement,
    DateTime? createdAt,
  }) = _ScenarioSource;

  factory ScenarioSource.fromJson(Map<String, dynamic> json) =>
      _$ScenarioSourceFromJson(json);
}
