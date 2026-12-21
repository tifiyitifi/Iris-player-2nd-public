/// Remembers the pair offset for DISPLAY while the pair is out of scope.
///
/// The effective offset is torn down when the foreground leaves the 作用范围
/// (a new foreground file clears the pin and the derived lock offset), which
/// would make the projected 副音 bar jump to 0 exactly when it starts showing
/// "what 副音 would play". This memory keeps the last offset seen while the
/// pair had one, and drops it only when the queue is rebuilt or the run is
/// explicitly restarted (`bgRunSeq`) - never on a scope change alone.
///
/// Display-only: the seek mapping never reads it (ADR 0028/0029 keep the
/// runtime's own offset authoritative).
class ProjectionOffsetMemory {
  int? _offsetMs;
  Object? _queueIdentity;
  int? _runSeq;

  /// The remembered offset (null before any in-effect sample, or after a
  /// queue rebuild / explicit restart).
  int? get offsetMs => _offsetMs;

  /// Feeds one build's values.
  ///
  /// [queueIdentity] is the queue LIST instance: every queue write replaces
  /// it, so identity is the cheap "the queue was rebuilt" signal (lists do not
  /// override equality). [offsetReady] is false while the pair has no usable
  /// offset; the memory then keeps its last value instead of resetting.
  void update({
    required Object? queueIdentity,
    required int runSeq,
    required bool offsetReady,
    required int offsetMs,
  }) {
    if (!identical(queueIdentity, _queueIdentity) || runSeq != _runSeq) {
      _queueIdentity = queueIdentity;
      _runSeq = runSeq;
      _offsetMs = null;
    }
    if (offsetReady) _offsetMs = offsetMs;
  }
}
