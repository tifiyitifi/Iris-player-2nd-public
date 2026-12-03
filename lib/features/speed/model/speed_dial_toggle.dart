/// Ring-dial speed corner target (ADR 0001).
///
/// The corner is the phone equivalent of the desktop Z key: it parks a custom
/// rate at 1.0 and restores it on the next tap. A phone has no X/C keys, so a
/// fresh install (no remembered regular rate) would otherwise have a dead
/// control. The last resort is the top-region transient speed.
///
/// Pure so the three cases are unit-testable without a widget tree. The result
/// is applied with a no-memory setter: the transient fallback must never be
/// promoted into `rateBeforeReset`.
library;

/// What a corner tap would apply, and whether it came from the fallback.
({double target, bool usesTransientFallback}) resolveDialSpeedToggle({
  required double rate,
  required double rateBeforeReset,
  required double transientRate,
}) {
  if (rate != 1.0) return (target: 1.0, usesTransientFallback: false);
  if (rateBeforeReset != 1.0) {
    return (target: rateBeforeReset, usesTransientFallback: false);
  }
  return (target: transientRate, usesTransientFallback: true);
}
