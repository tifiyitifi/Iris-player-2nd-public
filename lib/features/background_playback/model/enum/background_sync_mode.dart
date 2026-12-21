/// When a synced 副音 source mode re-applies its source set.
///
/// Meaningless in [BackgroundSourceMode.custom], where the sync never runs.
enum BackgroundSyncMode {
  /// Re-sync on every queue resolve (and on a foreground source change).
  automatic,

  /// Only when the user presses 「同步刷新」.
  manual,
}
