# Title overlay - recurrences

Symptoms that keep coming back and the couplings behind them.

## "The brief hover shows the media name again after an update"

A default change without a migration. The stored JSON of every existing
install keeps the old value, so only a fresh install sees the new default.
Any future default change needs the same marker + migration pair (TO-3).

## "My font-size-only edit was silently migrated away"

A whole-config deep compare against the old default. `fontSize` is part of the
same JSON but not part of "what is displayed"; comparing it marks an untouched
visibility set as customized. The comparison must stay on the five flags
(TO-3).

## "I saved the old default on purpose and it was migrated the next launch"

The marker was only set by the migration, not by an explicit save. Saving the
dialog is a user decision and must set it (TO-6).

## The two title configs moved together

`controlsTitleConfig` and `minimalTitleConfig` share `TitleOverlayConfig` and
its field defaults. Changing the model's own default would silently change the
control bar too; the minimal default must stay a separate `AppState`
`@Default` (TO-1).

## The metadata baseline vs the normalized state

Adopting the normalized (migrated) state as the persisted baseline means the
migration rows never land and the next launch re-runs it - and could undo a
choice. The baseline stays what the database holds (TO-7).
