/// Where an appended source/explicit item is pinned in the queue.
///
/// Only meaningful while the scenario order is [PlaybackOrder.custom]; outside
/// custom mode the placement is stored but ignored, so switching back to custom
/// restores the same head/tail blocks.
enum ScenarioPlacement {
  /// Pinned before the ordinary (base-order) middle block.
  head,

  /// Pinned after the ordinary (base-order) middle block.
  tail,
}
