import 'package:flutter/widgets.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/paginated_browser/models/generic_browser_models.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_actions.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_surface_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider_registry.dart';
import 'package:iris/features/scenario_playback/playback/scenario_playback_provider.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/scenario_queue_binding.dart';
import 'package:iris/utils/path_conv.dart';

/// The foreground instance's queue binding.
///
/// Every member keeps the historical foreground behaviour verbatim, so the
/// shared queue data source behaves exactly as before for this instance
/// (the 副音 binding is the only new data).
class ForegroundQueueBinding implements ScenarioQueueBinding {
  ForegroundQueueBinding({required this.scenarioId});

  final String scenarioId;

  PlaybackScenarioStore get _store => usePlaybackScenarioStore();

  @override
  ScenarioSurfaceTarget get target => ScenarioSurfaceTarget.foreground;

  @override
  ScenarioSurfacePolicy get policy => ScenarioSurfacePolicy.foreground;

  @override
  bool get vmEnabled => true;

  @override
  bool get tagViewEnabled => true;

  @override
  Future<ScenarioResolvePage> resolvePage({
    required int page,
    required int pageSize,
  }) =>
      _store.resolvePageFor(scenarioId, page: page, pageSize: pageSize);

  @override
  String? currentMediaKey(BuildContext context) =>
      _store.select(context, (s) => s.currentOccurrenceKey);

  @override
  String? currentIdentity() {
    // A non-active scenario has no live "playing item" of its own; the active
    // workspace's occurrence belongs to a different queue and must never drive
    // this view.
    if (_store.state.activeScenarioId != scenarioId) return null;
    return _store.state.currentOccurrenceKey;
  }

  @override
  bool rowOwnsCurrent(EffectivePlaybackItem item, String currentKey) {
    final itemKey = canonicalOccurrenceKey(
      item.occurrenceId.storageId,
      item.occurrenceId.path,
      item.occurrenceId.occurrenceIndex,
    );
    if (currentKey == itemKey) return true;
    // A merged row stands for many physical files: when the session books a
    // member that is not the row's anchor (a sibling-group advance, or a tag
    // hand-off that captured the live segment), the row still owns it.
    return item.vmChildren.any(
      (c) => currentKey == '${c.mediaKey}#${c.occurrenceIndex}',
    );
  }

  @override
  Future<int?> currentGlobalIndex() async {
    if (_store.state.activeScenarioId != scenarioId) {
      // A non-active scenario must locate ITS OWN persisted current item. The
      // active workspace's item belongs to a different queue and used to
      // highlight/scroll this row to an unrelated position.
      return (await _store.currentItemFor(scenarioId))?.virtualIndex;
    }
    if (await _store.getCurrentItem() == null) return null;
    // The provider owns the coherent-prefix locate and answers with the DENSE
    // display position - exactly the number `pageForIndex`, `rowInCurrentPage`
    // and the leading column work in.
    return PlaybackProviderRegistry.scenario.establishCurrentPosition();
  }

  @override
  Scenario? get saveWorkspace => _store.systemPlayingScenario;

  @override
  Stream<ScenarioQueueRevision>? get revisions => null;

  @override
  Future<void> onSurfaceOrderChanged() async {
    // The foreground has no cached order mirror: the scenario row IS its order.
  }

  @override
  Future<void> syncAfterQueueMutation() async {
    // Re-validate the ACTIVE scenario's current item: a removed playing entry
    // must not hang playback (B3). A queue surface for a non-active scenario
    // has no live player to re-check, same as [currentIdentity].
    if (_store.state.activeScenarioId != scenarioId) return;
    await _store.bumpPlaybackVersion();
    await ScenarioPlaybackProvider(store: _store).revalidateCurrent();
  }

  @override
  Widget? buildItemLeadingExtra(
    BuildContext context,
    EffectivePlaybackItem item,
  ) =>
      null;

  @override
  Widget? buildItemSubtitleOverride(
    BuildContext context,
    EffectivePlaybackItem item,
  ) =>
      null;

  @override
  List<GenericItemAction<EffectivePlaybackItem>> getItemTrailingExtras(
    BuildContext context,
    EffectivePlaybackItem item,
  ) =>
      const [];

  @override
  void dispose() {}

  @override
  Future<void> playItem(BuildContext context, EffectivePlaybackItem item) async {
    ScenarioPlaybackActions.playResolvedItem(
      context,
      store: _store,
      scenarioId: scenarioId,
      item: item,
    );
  }
}
