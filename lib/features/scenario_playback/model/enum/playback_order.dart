/// How a queue is ordered.
///
/// [sequential] and [shuffled] are shared with tag playback. [custom] is
/// scenario-only: it keeps the base sort as the middle of the queue and pins
/// explicitly appended batches to the head/tail of the queue (see
/// `ScenarioPlacement`). Tag playback never writes it.
enum PlaybackOrder {
  sequential,
  shuffled,
  custom,
}
