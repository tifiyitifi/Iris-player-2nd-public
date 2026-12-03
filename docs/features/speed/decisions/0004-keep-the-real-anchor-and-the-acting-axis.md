# 0004 - A speed session keeps its real rate and its acting axis

- Status: accepted
- Date: 2026-12-03

## Context

Two independent customisations broke the two-bar speed gesture:

- `speedStops` is a 0.1 grid, but the preset chips include rates such as 0.25x.
  The session snapped its start to the closest stop and wrote that stop on the
  first pan frame, even inside the dead zone, so holding still at 0.25x changed
  the playback rate to 0.2x/0.3x and rewrote the regular restore memory.
- The gesture editor allows a custom layout to assign any action to each pan
  axis. The session picked the horizontal axis whenever it was not `none`, so a
  layout with seek/volume on the horizontal pan and speed on the vertical one
  dispatched the non-speed action instead of adjusting the rate.

## Decision

- The session carries the real initial rate. Until a horizontal step actually
  moves the session, it reports that rate; row switching (vertical travel) is
  selection and does not count as movement. The first real step lands on the
  0.1 grid and from then on the grid is authoritative.
- The dual-axis session dispatches only the pan axis assigned a speed action
  (`updateTransientSpeed` or `updatePlaybackRateFromSelector`), preferring the
  horizontal axis when both carry one.
- A dead-zone frame never writes the rate; the selector still shows the real
  anchor rate.

## Consequences

- 0.25x stays 0.25x until the user steps, and the restore memory is untouched.
- A custom layout that moves speed to the vertical pan works; a layout that
  leaves speed on no axis runs no speed action.
- The UI can show an off-grid anchor value while the bars remain a 0.1 grid.

## Rejected

- **Snap preset rates to the grid**: 0.25x is a real playback rate the preset
  chips offer; silently changing it is the defect.
- **Always dispatch horizontal and let the executor ignore it**: the horizontal
  intent would still run the custom non-speed action.
