import 'package:flutter/foundation.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';

/// One row of a scenario order menu (the popup's value type).
///
/// The order doubles as the render order: `shuffled`, `original`, `custom`, then
/// the four concrete sort fields, matching every order menu in the feature.
enum ScenarioOrderChoice {
  shuffled,
  original,
  custom,
  name,
  modifiedAt,
  durationMs,
  sizeInBytes,
}

extension ScenarioOrderChoiceField on ScenarioOrderChoice {
  /// The sort field a concrete row selects.
  ///
  /// `shuffled` and `original` carry none: shuffling is an order, and
  /// [ScenarioOrderChoice.original] is an ACTION that restores the captured
  /// queue-generation rule (`Scenario.originalSortField`) — the rule is always
  /// just another (field, direction) pair, so it has no field of its own.
  ///
  /// `custom` carries none either: it pins explicitly appended batches to the
  /// head/tail and keeps the current field as the base order.
  ScenarioSortField? get sortField {
    switch (this) {
      case ScenarioOrderChoice.name:
        return ScenarioSortField.name;
      case ScenarioOrderChoice.modifiedAt:
        return ScenarioSortField.modifiedAt;
      case ScenarioOrderChoice.durationMs:
        return ScenarioSortField.durationMs;
      case ScenarioOrderChoice.sizeInBytes:
        return ScenarioSortField.sizeInBytes;
      case ScenarioOrderChoice.shuffled:
      case ScenarioOrderChoice.original:
      case ScenarioOrderChoice.custom:
        return null;
    }
  }
}

/// The ONE order-menu row to mark as active.
///
/// Shuffled wins when the scenario is shuffled, then custom wins when the
/// scenario is in the head/tail mode; otherwise the CONCRETE sort field wins.
///
/// [ScenarioOrderChoice.original] is deliberately never returned: the captured
/// generation rule is not a separate state, it is a (field, direction) pair. It
/// used to be aliased onto its matching field and take priority, so a queue
/// captured from a page sorted by NAME could never show "Name" as active —
/// clicking Name only flipped the arrow while the menu kept pointing at
/// Original, which reads as a dead click. Callers keep the row as an action and
/// name the field it restores in its label.
ScenarioOrderChoice resolveScenarioOrderChoice({
  required PlaybackOrder order,
  required ScenarioSortField sortField,
}) {
  if (order == PlaybackOrder.shuffled) return ScenarioOrderChoice.shuffled;
  if (order == PlaybackOrder.custom) return ScenarioOrderChoice.custom;
  switch (sortField) {
    case ScenarioSortField.name:
      return ScenarioOrderChoice.name;
    case ScenarioSortField.modifiedAt:
      return ScenarioOrderChoice.modifiedAt;
    case ScenarioSortField.durationMs:
      return ScenarioOrderChoice.durationMs;
    case ScenarioSortField.sizeInBytes:
      return ScenarioOrderChoice.sizeInBytes;
  }
}

/// What choosing a row of the order menu does to the scenario it addresses.
///
/// The rendered menu already reads the ADDRESSED scenario; the mutation plan
/// must read the same one (a shared surface serves two instances, and the
/// foreground's order state is not the 副音's).
enum ScenarioOrderOp {
  /// Turn shuffle on (the scenario is currently sequential/custom).
  toggleShuffle,

  /// Reverse the current shuffle (the scenario is already shuffled).
  toggleShuffleDirection,

  /// Switch to the custom head/middle/tail order.
  setCustomOrder,

  /// Switch to a concrete sort field + direction (`setSortFor` exits shuffle
  /// and custom itself, so no separate toggle is needed).
  setSort,

  /// Nothing to do (e.g. Original when no rule was ever captured).
  none,
}

@immutable
class ScenarioOrderPlan {
  const ScenarioOrderPlan(this.op, {this.field, this.direction});

  final ScenarioOrderOp op;
  final ScenarioSortField? field;
  final SortDirection? direction;

  @override
  bool operator ==(Object other) =>
      other is ScenarioOrderPlan &&
      other.op == op &&
      other.field == field &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(op, field, direction);

  @override
  String toString() =>
      'ScenarioOrderPlan($op, ${field?.name ?? '-'}, ${direction?.name ?? '-'})';
}

/// Pure plan for one order-menu choice, computed from the ADDRESSED scenario's
/// own order state.
ScenarioOrderPlan planScenarioOrderChoice({
  required Scenario? scenario,
  required ScenarioOrderChoice choice,
}) {
  final PlaybackOrder order = scenario?.order ?? PlaybackOrder.sequential;
  final ScenarioSortField sortField =
      scenario?.sortField ?? ScenarioSortField.name;
  final SortDirection sortDirection =
      scenario?.sortDirection ?? SortDirection.asc;
  switch (choice) {
    case ScenarioOrderChoice.shuffled:
      return order == PlaybackOrder.shuffled
          ? const ScenarioOrderPlan(ScenarioOrderOp.toggleShuffleDirection)
          : const ScenarioOrderPlan(ScenarioOrderOp.toggleShuffle);
    case ScenarioOrderChoice.custom:
      return const ScenarioOrderPlan(ScenarioOrderOp.setCustomOrder);
    case ScenarioOrderChoice.original:
      final original = scenario?.originalSortField;
      if (original == null) {
        return const ScenarioOrderPlan(ScenarioOrderOp.none);
      }
      final direction = sortField == original
          ? (sortDirection == SortDirection.asc
              ? SortDirection.desc
              : SortDirection.asc)
          : SortDirection.asc;
      return ScenarioOrderPlan(
        ScenarioOrderOp.setSort,
        field: original,
        direction: direction,
      );
    case ScenarioOrderChoice.name:
    case ScenarioOrderChoice.modifiedAt:
    case ScenarioOrderChoice.durationMs:
    case ScenarioOrderChoice.sizeInBytes:
      final target = choice.sortField!;
      final isCurrent = sortField == target;
      final direction = isCurrent
          ? (sortDirection == SortDirection.asc
              ? SortDirection.desc
              : SortDirection.asc)
          : target.naturalDirection;
      return ScenarioOrderPlan(
        ScenarioOrderOp.setSort,
        field: target,
        direction: direction,
      );
  }
}
