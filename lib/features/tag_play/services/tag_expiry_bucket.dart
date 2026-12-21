/// Coarse wall-clock bucket for anything cached or persisted from tag
/// membership.
///
/// A member can expire by the tag's retention window with NO membership write,
/// so a revision-only cache key (or queue generation signature) kept serving it
/// until a restart or a sweep. Including this bucket in the key means the next
/// read after it rolls re-resolves and drops the expired rows.
///
/// One minute is a deliberate trade-off: finer buckets re-resolve more often
/// for nothing, coarser ones keep an expired row visible longer. Nothing here
/// is persisted as a value - the bucket only feeds cache/signature keys.
const Duration kTagExpiryBucket = Duration(minutes: 1);

int tagExpiryBucketOf(DateTime now) =>
    now.millisecondsSinceEpoch ~/ kTagExpiryBucket.inMilliseconds;
