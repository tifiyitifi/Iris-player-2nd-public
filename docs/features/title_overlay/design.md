# Title overlay - design

## Data model

`TitleOverlayConfig` (Freezed) carries five visibility flags
(`showAppIcon`, `showBattery`, `showTime`, `showQueueIndex`, `showMediaName`)
and `fontSize`. Two independent instances live on `AppState`:

| Field | Consumer | Default |
| --- | --- | --- |
| `controlsTitleConfig` | the full control bar | `TitleOverlayConfig()` |
| `minimalTitleConfig` | the brief progress hover | `kDefaultMinimalTitleConfig` |

The defaults are named constants in `title_overlay_config.dart` so the
migration and the `@Default` cannot drift apart:

- `kLegacyMinimalTitleConfig` - the old minimal default (all fields shown,
  font 16);
- `kDefaultMinimalTitleConfig` - media name hidden, font 16.

## Rendering

`MinimalProgressOverlay` shows only while `isShowProgress && !isShowControl`
and the foreground is a video. It hands `minimalTitleConfig` to `TitleArea`
-> `TitleOverlayView`, which renders each field behind its flag. The media
name is the only `Expanded` child, so hiding it simply leaves the remaining
indicators packed at the start of the row.

## One-time migration

`migrateMinimalTitleConfig` is a pure function
`({config, alreadyMigrated}) -> ({config, migrated})`:

1. `alreadyMigrated` -> return the config untouched.
2. Compare the **five visibility flags** with `kLegacyMinimalTitleConfig`.
   Font size is deliberately excluded: the requirement is about "what is
   displayed", and a user who only resized the font never changed that.
3. Equal -> `showMediaName = false`, font size preserved.
4. Different -> keep the config (the user owns it).

The marker (`AppState.minimalTitleMigrated`) is always returned as `true`, so
the decision is final: a user who later re-creates the old default on purpose
is never migrated again. `updateMinimalTitleConfig` sets the marker too - an
explicit save is a choice even when it stores the old default.

## Persistence invariant

`_normalizeLoaded` runs on both load paths (metadata rows and legacy blob), so
the migration is source-agnostic. In metadata mode the store's diff baseline
is the rows the database actually holds, not the normalized state: the
migrated config and the marker are persisted together on the next AppState
write, exactly like the gesture migration markers. Until then the migration is
re-computed in memory on every launch, which is idempotent because the
migrated value no longer matches the old default.
