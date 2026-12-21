# 0019 - The addressed scenario decides its order, play rows and preview highlight

- Date: 2026-12-15
- Status: accepted
- Private history: working tree (2026-12-15)
- Superseded by: none

## Context

ADR 0017 made the scenario surface address a target. The 副音 queue and
preview share one implementation with the foreground, but several paths still
read the global foreground state instead of the addressed scenario:

- Choosing a row of the queue's order menu read the ACTIVE scenario to decide
  the mutation (shuffled -> direction flip vs shuffle on; same-field direction
  toggle vs natural direction; the captured "Original" rule). With two
  instances whose order state differs, a click on the 副音 order menu could turn
  the 副音 shuffle off because the foreground was sequential, or do nothing.
- The sort-value label and the new-window wrap read the foreground scenario's
  sort field and repeat mode.
- Playing a row from the Sources / Browse pages or the queue's Playlist action
  went through the foreground-only action, which asked for an Override confirm
  and replaced the playing foreground workspace even when the surface belonged
  to 副音 (the same class as the preview bug fixed in background ADR 0036).
- The preview's current-item highlight read the foreground occurrence mirror.

## Decision

- `planScenarioOrderChoice(scenario, choice)` is a pure planner computed from
  the ADDRESSED scenario's own state; `_applyOrderChoice` executes the plan on
  the addressed scenario id. The menu already rendered from the addressed
  scenario, so display and mutation now agree.
- Sort-value labels and the row new-window wrap read the addressed scenario.
- A playable row on a background-target surface routes through
  `playBgResolvedItem` (identity-based landing on the 副音 runtime); only a
  foreground-target surface uses the foreground play action.
- A background-target preview's `isCurrentItem` reads the 副音 store's current
  file (`mappedFile ?? queue[currentIndex]`) instead of the foreground's
  occurrence key.

## Consequences

- The shared queue menu's order actions are symmetric for both instances; a
  background-target order change is reported back through the binding
  (`onSurfaceOrderChanged`), which the runtime uses to reload its window.
- A future play entry point must choose its route from the surface target, not
  from a default parameter.
