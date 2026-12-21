import 'package:flutter/widgets.dart';
import 'package:iris/features/paginated_browser/models/generic_browser_models.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_surface_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';

/// One instance-side revision the queue must react to.
enum ScenarioQueueRevision {
  /// The playing row may have moved: re-check the follow token and repaint.
  identity,

  /// The loaded rows' content changed (a duration backfill): re-resolve the
  /// page in place.
  rows,
}

/// What one queue surface depends on from the playback instance it renders.
///
/// The queue page and its data source are ONE implementation for both
/// instances (ADR 0034); everything that must differ is answered here. The
/// contract deliberately holds no product decision: capabilities come from
/// [policy], and the remaining members are the instance's own data (which
/// scenario resolves, which row is playing, which transport a tap drives).
///
/// Kept as an interface so the shared data source can be exercised against a
/// fake without a database or a player.
abstract class ScenarioQueueBinding {
  /// Which playback instance this queue addresses.
  ScenarioSurfaceTarget get target;

  /// The capabilities this instance exposes (parity unless closed).
  ScenarioSurfacePolicy get policy;

  /// Whether Virtual Media may merge rows in this instance's list.
  ///
  /// Foreground follows the resolver's gate; 副音 keeps real single files
  /// because its engine aligns one file at a time (ADR 0002/0025).
  bool get vmEnabled;

  /// Whether the global tag view may drive this instance's list.
  ///
  /// The tag view is a foreground browsing mode over the active workspace;
  /// a 副音 queue always shows its own scenario.
  bool get tagViewEnabled;

  /// Resolves one page of this instance's queue.
  Future<ScenarioResolvePage> resolvePage({
    required int page,
    required int pageSize,
  });

  /// Canonical key of the row that represents the playing item, or null.
  ///
  /// Called during build, so an implementation may subscribe to the store it
  /// reads (`select`); the queue repaints when the key changes.
  String? currentMediaKey(BuildContext context);

  /// Identity of the playing item for the follow-on-switch token (plain read,
  /// safe outside build). The queue pairs it with its own row generation.
  String? currentIdentity();

  /// Whether [item] is the row that represents [currentKey].
  ///
  /// Foreground: a merged row owns every member it stands for. 副音: exact
  /// key equality (every row is a real single file).
  bool rowOwnsCurrent(EffectivePlaybackItem item, String currentKey);

  /// Whole-list 0-based position of the current item, or null.
  Future<int?> currentGlobalIndex();

  /// The workspace the Save / Save As commands operate on.
  ///
  /// Foreground follows the system-playing workspace; 副音 saves its own
  /// workspace row.
  Scenario? get saveWorkspace;

  /// Instance-side revision events, or null when the shared page already
  /// listens to the store that publishes them (foreground).
  Stream<ScenarioQueueRevision>? get revisions;

  /// Extra leading-column decoration (scheduler-owned display), or null.
  Widget? buildItemLeadingExtra(
    BuildContext context,
    EffectivePlaybackItem item,
  );

  /// Row subtitle that replaces the shared meta row, or null to keep it.
  Widget? buildItemSubtitleOverride(
    BuildContext context,
    EffectivePlaybackItem item,
  );

  /// Extra row menu entries appended to the shared ones.
  List<GenericItemAction<EffectivePlaybackItem>> getItemTrailingExtras(
    BuildContext context,
    EffectivePlaybackItem item,
  );

  /// Plays [item] on this instance's transport.
  Future<void> playItem(BuildContext context, EffectivePlaybackItem item);

  /// Called after an ORDER change (shuffle / sort / custom) written through
  /// this queue's own menu.
  ///
  /// The 副音 instance mirrors the workspace's order/seed into its own store for
  /// synchronous reads, so a write that bypasses the store would leave that
  /// mirror stale (and a later start would "restore" the old order). The
  /// foreground has no such mirror: its default is a no-op.
  Future<void> onSurfaceOrderChanged() async {}

  /// Called after a mutation of this instance's queue (remove / exclude /
  /// batch) changed its effective stream.
  ///
  /// The addressed instance decides what that means: the foreground
  /// re-validates its current item so playback never hangs on a removed entry
  /// (B3); the 副音 runtime owns its queue and reconciles from the source
  /// revision instead (ADR 0043).
  Future<void> syncAfterQueueMutation();

  /// Releases instance resources held by the binding (its revision source).
  void dispose();
}
