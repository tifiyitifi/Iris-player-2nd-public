/// Where an open queue view should move after an append (decision 0010).
///
/// The append report already says the queue grew; a batch pinned to the head or
/// the tail of a long queue can still sit outside the visible page, so the drop
/// reads as "nothing happened". The reveal is a ONE-SHOT hint carried with the
/// `notifyQueueRefetch` signal — it never changes the order itself.
enum QueueReveal {
  /// Leave the viewport alone (the ordinary content-refresh rule).
  none,

  /// The batch landed at the head: show the first page.
  head,

  /// The batch landed at the tail: show the last page.
  tail,
}

/// The page a [reveal] must show, or null when the viewport is already there.
int? revealTargetPage(
  QueueReveal reveal, {
  required int totalItems,
  required int pageSize,
  required int currentPage,
}) {
  if (reveal == QueueReveal.none || pageSize <= 0) return null;
  final target = switch (reveal) {
    QueueReveal.head => 0,
    QueueReveal.tail => totalItems <= 0 ? 0 : (totalItems - 1) ~/ pageSize,
    QueueReveal.none => currentPage,
  };
  return target == currentPage ? null : target;
}
