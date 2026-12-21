/// One-time reset of the 副音 startup resource flags (E).
///
/// [keepWarmPlayer] and [startArmed] used to default ON, so every upgraded
/// install would keep building the secondary engine at launch. The current
/// requirement is "no 副音 resources at launch, load on demand, keep them for
/// the session", and old persisted settings may be discarded: while
/// [kBgResourceDefaultsMarker] is absent, the stored rows are IGNORED and both
/// flags read false.
///
/// Deliberately no write during load: the store loads while the settings module
/// is still settling, and writing AUX rows from inside `load()` deadlocked the
/// startup. The marker is written by the setters instead, so a later deliberate
/// opt-in survives.
library;

/// AUX field name of the one-time marker (`bg.resourceDefaultsV2`).
const String kBgResourceDefaultsMarker = 'resourceDefaultsV2';

/// AUX field name of the one-time SHUFFLE adoption marker (`bg.shuffleAdopted`).
///
/// The 副音 store used to infer "the legacy shuffle was never adopted" from the
/// scenario still being sequential with no seed. The shared queue menu writes
/// that same shape when the user turns shuffle OFF, so the inference re-enabled
/// a deliberate choice. A marker makes the adoption run at most once.
const String kBgShuffleAdoptedMarker = 'shuffleAdopted';

/// Effective startup flags.
///
/// Pure so the once-only rule is testable without a settings database; the
/// store applies it while merging the `bg.` AUX rows.
({bool keepWarm, bool startArmed}) bgResourceFlagsAfterReset({
  required bool markerPresent,
  required bool keepWarm,
  required bool startArmed,
}) {
  if (markerPresent) {
    return (keepWarm: keepWarm, startArmed: startArmed);
  }
  return (keepWarm: false, startArmed: false);
}
