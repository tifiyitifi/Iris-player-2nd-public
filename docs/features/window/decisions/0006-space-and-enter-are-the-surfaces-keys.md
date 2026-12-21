# 0006 — Space and Enter are the player surface's keys

Status: accepted (2026-12-15)

## Context

The player's shortcuts are dispatched through the **global** `HardwareKeyboard`
pipeline (`useGlobalKeyboard`), because a widget-scoped listener went deaf as
soon as primary focus moved into the docked playlist. That pipeline cannot
consume a key: `KeyEventManager` dispatches the `KeyMessage` to the focus
system *after* the handlers run, so every press is also a normal framework key
event. `WidgetsApp` maps `Space` and `Enter` to `ActivateIntent`.

Every transport and title-bar control was a plain `IconButton`, i.e. a focus
stop. Once a click had put focus on one of them, a press of Space ran **both**
the player's play/pause shortcut and that button's `onPressed`:

- focused **Stop** → playback stopped instead of pausing;
- focused **close** → the app quit, which read as "Space crashed the player";
- focused play/pause → the two toggles cancelled out ("Space did nothing").

The same defect was already recorded for the browser toolbar readout
(`browser_bar_primitives.dart`), where the fix was `canRequestFocus: false`.

## Decision

The player route owns `Space` and `Enter`:

1. `PlayerFocusShell` maps `Space`, `Enter` and `NumpadEnter` to an inert
   intent (`PlayerActivateGuardIntent`) with a no-op action, so `ActivateIntent`
   is never produced inside the player route.
2. The title bar and the transport chrome (`ControlBar`, `LegacyControlBar`)
   are wrapped in `ExcludeFocus`: they are pointer-only chrome, so a click no
   longer parks keyboard focus on them.

Dialogs, popups and editors are separate routes; they keep their own key
handling and are unaffected.

## Consequences

- Space/Enter always mean play/pause and fullscreen in the player, whatever was
  clicked last. A focused list row is no longer "activated" by Space either.
- Player chrome loses Tab reachability. Every one of those buttons has a
  keyboard binding (`F5`, `F6`, `Alt+X`, …), so no action becomes unreachable.
- The player route must stay free of text fields. Adding one would make Space
  unusable there; a field belongs in a dialog or popup route.
- Consuming the key at the `HardwareKeyboard` layer was rejected: returning
  `true` there only affects the platform's "handled" flag, not the framework
  dispatch (verified in `hardware_keyboard.dart`), so it cannot fix this.

## Covered by

`F:player_surface_focus_test#Space/Enter never activate a focused control inside the player surface`
and its baseline sibling
`F:player_surface_focus_test#without the surface, Space still activates the focused control`.
