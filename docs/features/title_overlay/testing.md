# Title overlay - testing

## Gates

| Gate | Command | When |
| --- | --- | --- |
| Feature tests | `flutter test test/minimal_title_overlay_migration_test.dart` | every change here |
| Register | `pwsh -NoProfile -File scripts/check-title-overlay-rules.ps1` | every change to `rules.md` / `decisions/` |
| Full suite | `flutter test` | before a commit |
| Lint | `flutter analyze` | before a commit |

## Fixtures

- The pure migration is tested without any store.
- The widget cases pump `TitleOverlayView` inside a `MaterialApp` with the
  real localization delegates. `pumpAndSettle` is required: the localization
  libraries load deferred, and a single `pump` renders nothing.
- The store cases mirror `gesture_tap_guard_migration_test.dart`: an in-memory
  Drift database, `MetaSettingsModule.init`, a `MemoryKvStore` blob and
  `StateBridge.encodeRows` rows with the marker removed (an upgraded install
  whose snapshot predates it).

## Device checks

None (`M` is not used by this register).
