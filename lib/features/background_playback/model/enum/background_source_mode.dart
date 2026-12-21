/// How the 副音 workspace's source set is maintained.
///
/// The workspace is a real scenario, so its sources are ordinary source rows.
/// This mode only decides WHO writes the default set: the sync (see
/// [BackgroundSyncMode]) or the user (`custom`).
enum BackgroundSourceMode {
  /// Only the reserved 「副音备选」 tag.
  tagOnly,

  /// The reserved tag plus a source-level mirror of the paired foreground
  /// workspace. The product default (ADR 0025/0033).
  tagAndForeground,

  /// Only the foreground mirror.
  foregroundOnly,

  /// Self-chosen scenario play: the sync never writes; the user owns the rows
  /// (loaded scenario, manual edits, Save As).
  custom,
}
