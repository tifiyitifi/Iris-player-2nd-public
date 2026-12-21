import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/view/sort/scenario_order_choice.dart';

Scenario _scenario({
  PlaybackOrder order = PlaybackOrder.sequential,
  ScenarioSortField sortField = ScenarioSortField.name,
  SortDirection sortDirection = SortDirection.asc,
  ScenarioSortField? originalSortField,
}) =>
    Scenario(
      id: 's',
      name: 's',
      order: order,
      sortField: sortField,
      sortDirection: sortDirection,
      originalSortField: originalSortField,
    );

void main() {
  group('the order menu plan reads the addressed scenario', () {
    test('a shuffled choice flips direction only when it is shuffled', () {
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(order: PlaybackOrder.shuffled),
          choice: ScenarioOrderChoice.shuffled,
        ),
        const ScenarioOrderPlan(ScenarioOrderOp.toggleShuffleDirection),
      );
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(order: PlaybackOrder.sequential),
          choice: ScenarioOrderChoice.shuffled,
        ),
        const ScenarioOrderPlan(ScenarioOrderOp.toggleShuffle),
      );
    });

    test('a concrete field toggles only its own direction', () {
      // Same field -> flip the direction.
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(
            order: PlaybackOrder.shuffled,
            sortField: ScenarioSortField.modifiedAt,
            sortDirection: SortDirection.asc,
          ),
          choice: ScenarioOrderChoice.modifiedAt,
        ),
        const ScenarioOrderPlan(
          ScenarioOrderOp.setSort,
          field: ScenarioSortField.modifiedAt,
          direction: SortDirection.desc,
        ),
      );
      // A different field starts from its natural direction.
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(
            sortField: ScenarioSortField.modifiedAt,
            sortDirection: SortDirection.asc,
          ),
          choice: ScenarioOrderChoice.sizeInBytes,
        ),
        const ScenarioOrderPlan(
          ScenarioOrderOp.setSort,
          field: ScenarioSortField.sizeInBytes,
          direction: SortDirection.desc,
        ),
      );
    });

    test('original restores the captured field and flips when it is current',
        () {
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(
            sortField: ScenarioSortField.modifiedAt,
            sortDirection: SortDirection.asc,
            originalSortField: ScenarioSortField.modifiedAt,
          ),
          choice: ScenarioOrderChoice.original,
        ),
        const ScenarioOrderPlan(
          ScenarioOrderOp.setSort,
          field: ScenarioSortField.modifiedAt,
          direction: SortDirection.desc,
        ),
      );
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(
            sortField: ScenarioSortField.name,
            originalSortField: ScenarioSortField.modifiedAt,
          ),
          choice: ScenarioOrderChoice.original,
        ),
        const ScenarioOrderPlan(
          ScenarioOrderOp.setSort,
          field: ScenarioSortField.modifiedAt,
          direction: SortDirection.asc,
        ),
      );
    });

    test('an absent original rule is a no-op', () {
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(),
          choice: ScenarioOrderChoice.original,
        ),
        const ScenarioOrderPlan(ScenarioOrderOp.none),
      );
    });

    test('custom switches the addressed scenario to custom order', () {
      expect(
        planScenarioOrderChoice(
          scenario: _scenario(order: PlaybackOrder.shuffled),
          choice: ScenarioOrderChoice.custom,
        ),
        const ScenarioOrderPlan(ScenarioOrderOp.setCustomOrder),
      );
    });
  });
}
