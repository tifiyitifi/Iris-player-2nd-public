import 'dart:ui';

/// One armed region: the normalized rect and the instant the lock expires.
class _ArmedTapGuard {
  _ArmedTapGuard(this.rect, this.until);

  final Rect rect;
  final DateTime until;
}

/// Runtime-only, per-region single-tap lock.
///
/// A confirmed double tap inside a guard-enabled double-tap region arms THAT
/// region's rect; single taps landing in the same rect are swallowed until the
/// window ends. Nothing here is persisted, so the lock dies with the player
/// session (see docs/features/gesture-regions/decisions/0003).
///
/// Times are injected instead of read from [DateTime.now] so expiry and
/// re-arming are unit-testable without waiting.
class TapSuppressionWindow {
  final List<_ArmedTapGuard> _armed = <_ArmedTapGuard>[];

  /// Arms [normalizedRect] until [now] + [window]. Re-arming an already armed
  /// rect restarts (does not extend) its window; a non-positive window is a
  /// no-op, so a misconfigured 0 cannot lock anything.
  void arm({
    required Rect normalizedRect,
    required DateTime now,
    required Duration window,
  }) {
    _prune(now);
    if (window <= Duration.zero) return;
    _armed.removeWhere((entry) => entry.rect == normalizedRect);
    _armed.add(_ArmedTapGuard(normalizedRect, now.add(window)));
  }

  /// True while any armed rect still contains [normalizedPos] at [now].
  bool blocks({required Offset normalizedPos, required DateTime now}) {
    _prune(now);
    for (final entry in _armed) {
      if (entry.rect.contains(normalizedPos)) return true;
    }
    return false;
  }

  /// Drops every armed region (used when the guard configuration changes).
  void clear() => _armed.clear();

  void _prune(DateTime now) {
    _armed.removeWhere((entry) => !entry.until.isAfter(now));
  }
}
