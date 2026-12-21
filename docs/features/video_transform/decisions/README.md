# Decisions - Picture adjustment

Append-only. A reversed decision keeps its text and gains a `Superseded by`
line. Decision numbers are never reused.

| ID | Decision | Status |
| --- | --- | --- |
| [0001](0001-transform-in-the-flutter-surface.md) | The geometric transform lives in the Flutter surface | accepted |
| [0002](0002-session-scoped-not-persisted.md) | Picture adjustment is session-scoped, not persisted | superseded by 0010 (still runtime-only) |
| [0003](0003-color-via-native-backend-api.md) | Color uses the native backend API, independent of geometry | accepted |
| [0004](0004-bake-orientation-into-the-saved-frame.md) | Bake orientation into the saved frame | accepted |
| [0005](0005-rotate-then-mirror-display-space.md) | Rotate first, mirror second (display space) | accepted |
| [0006](0006-entry-in-the-more-menu.md) | The entry lives in the More menu | accepted |
| [0007](0007-per-item-reset.md) | Reset one control at a time | accepted |
| [0008](0008-media-tracker-on-the-store.md) | The media tracker lives on the store | accepted |
| [0009](0009-gravity-switch-in-the-panel.md) | A global gravity switch lives in the panel | accepted |
| [0010](0010-scope-once-vs-always.md) | The adjustment carries a scope: this playback or every playback | accepted |
