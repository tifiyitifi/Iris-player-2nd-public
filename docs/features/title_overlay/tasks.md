# Title overlay - open work and accepted gaps

## Open work

- None.

## Accepted gaps

- `useClassicTitleBar = true` draws a plain text title in the brief hover and
  ignores `minimalTitleConfig`; the new default does not apply on that path.
  The classic bar is a deliberate legacy look, so it is left as is.
- The migration is persisted with the first AppState write after the load.
  An untouched install re-runs it in memory each launch until then; the
  visibility comparison makes that idempotent.
- No golden test of `MinimalProgressOverlay` itself - its composition is
  covered through `TitleOverlayView` with the same config it passes down.
