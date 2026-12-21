# 0001 - Hide the minimal overlay's media name by default

- Status: accepted
- Date: 2026-12-20

## Context

The brief progress hover (a fast-forward / backward tap with the control bar
hidden) rendered the full title line: battery, time, queue index and the media
name. The name is the longest field and repeats what the user is watching; on
a phone it is exactly the clutter the hover is meant to avoid. The connected
device already carried the hand-tuned result (media name off, smaller font),
which only proves users had to fix it one by one.

The stored value cannot say "never touched" by itself: it is a plain JSON
config. A user who only changed the font size, or who deliberately saved the
old default, must not be silently rewritten.

## Decision

The minimal overlay's default hides the media name; the other indicators and
the font size stay.

A stored config is migrated once when its **five visibility flags** still
equal the old default - font size is ignored because it is not "what is
displayed". The stored font size is preserved. A marker
(`minimalTitleMigrated`) makes the decision final, and saving the dialog sets
it too, so an explicit choice always wins.

The control bar's own config reuses the same model but keeps its default: the
model-level field defaults are untouched, only the minimal `AppState`
`@Default` changes.

## Consequences

- Fresh installs and never-customized installs stop showing the name.
- Customized installs (including the connected phone) are untouched.
- Every later default change needs its own marker + migration pair.
- The classic title bar path ignores the config and is unaffected.

## Rejected

- Comparing the whole config (including `fontSize`) - a font-only edit would
  be treated as customization and the requirement "didn't change what is
  displayed" would not migrate.
- Migrating without a marker - a later deliberate old default would be
  rewritten on every launch.
- Changing `TitleOverlayConfig.showMediaName`'s own default - it would also
  hide the name in the full control bar.
