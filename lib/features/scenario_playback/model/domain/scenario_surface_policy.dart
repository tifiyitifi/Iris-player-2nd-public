import 'package:flutter/foundation.dart';

/// A product capability a scenario surface may expose.
///
/// The capability set is the SAME for every playback instance; an instance
/// only carries an explicit CLOSED list (see [ScenarioSurfacePolicy]). Adding
/// a capability therefore never requires a branch in the page or the data
/// source - it is either closed by the instance's data or it is not.
enum ScenarioSurfaceCapability {
  /// Merge adjacent segments into one virtual row (Virtual Media).
  virtualMerge,

  /// Make this surface's scenario the foreground's active one.
  setAsActiveForeground,

  /// Open a row in a new window / a neighbor window.
  openInNewWindow,

  /// The scenario tab hosted by the storages database.
  storagesDbTabs,
}

/// The capabilities one scenario surface exposes.
///
/// Parity is the DEFAULT: an empty [closed] set means everything is allowed.
/// 副音 is a deliberately restricted second scenario play (ADR 0034), so its
/// restrictions are this data - never an architectural fork.
@immutable
class ScenarioSurfacePolicy {
  const ScenarioSurfacePolicy({this.closed = const {}});

  /// Capabilities this surface does NOT expose.
  final Set<ScenarioSurfaceCapability> closed;

  /// Whether [capability] is exposed by this surface.
  bool allows(ScenarioSurfaceCapability capability) =>
      !closed.contains(capability);

  /// The foreground's surface: every capability is allowed.
  static const ScenarioSurfacePolicy foreground = ScenarioSurfacePolicy();

  /// 副音's surface: VM merge, set-as-active-foreground, open-in-new-window
  /// and the storagedb scenario tab are closed by product decision
  /// (ADR 0034).
  static const ScenarioSurfacePolicy background = ScenarioSurfacePolicy(
    closed: {
      ScenarioSurfaceCapability.virtualMerge,
      ScenarioSurfaceCapability.setAsActiveForeground,
      ScenarioSurfaceCapability.openInNewWindow,
      ScenarioSurfaceCapability.storagesDbTabs,
    },
  );

  @override
  bool operator ==(Object other) =>
      other is ScenarioSurfacePolicy && setEquals(other.closed, closed);

  @override
  int get hashCode => Object.hashAllUnordered(closed);
}
