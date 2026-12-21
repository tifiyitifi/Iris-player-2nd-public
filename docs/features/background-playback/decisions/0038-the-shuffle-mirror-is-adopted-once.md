# 0038 - The shuffle mirror is adopted once, by a marker

- Date: 2026-12-14
- Status: accepted
- Private history: working tree (2026-12-14)
- Superseded by: none

## Context

ADR 0033 moved order and seed to the scenario. The Sub Audio store kept a
mirror (`shuffle`, `shuffleSeed`) for synchronous reads, and a one-time upgrade
carried a legacy KV "shuffle ON" into a scenario that was still sequential with
no seed.

That inference assumed the only way to reach "sequential with no seed" was "the
upgrade has not run yet". The shared queue menu broke the assumption: it writes
the scenario through `toggleShuffleFor`, which clears the seed but never touches
the Sub Audio mirror. The next start then saw the exact shape the upgrade
looked for and re-enabled the shuffle the user had just turned OFF.

## Decision

- A persisted AUX marker (`bg.shuffleAdopted`) records that the adoption has
  happened. The adoption runs at most once per install.
- Every explicit shuffle choice (the store's own toggle) also writes the marker,
  so a later OFF can never be mistaken for "not adopted yet".
- The shared queue surface reports its order changes through
  `ScenarioQueueBinding.onSurfaceOrderChanged`; the Sub Audio binding re-reads
  the scenario into the mirror, which also keeps the repeat/shuffle display from
  drifting when the change came from that menu.
