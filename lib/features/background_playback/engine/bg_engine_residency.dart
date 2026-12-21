import 'package:flutter/foundation.dart' show visibleForTesting;

/// Session residency of the 副音 engine.
///
/// Releasing the native player and rebuilding it later is what paints the
/// black flash, so once an engine was built it stays until the process exits,
/// even when 副音 is disabled and the warm-keep preference is off. The two
/// inputs only decide whether to BUILD; the latch decides whether to RELEASE.
class BgEngineResidency {
  bool _resident = false;

  bool get resident => _resident;

  /// Whether the scope should hold an engine right now.
  bool want({required bool enabled, required bool keepWarm}) =>
      enabled || keepWarm || _resident;

  /// Records that an engine exists for the rest of the session.
  void markBuilt() => _resident = true;

  @visibleForTesting
  void reset() => _resident = false;
}
