# Background playback - specification

Requirements only. `design.md` holds the mechanism; `rules.md` maps each
requirement to the cases that hold it.

## Glossary

| Term | Meaning |
| --- | --- |
| Sub Audio (副音) | the second, independent engine that plays a different real video's audio |
| foreground | the primary video and its player |
| control target | which engine the shared controls, gestures and shortcuts drive |
| candidate pool | the active membership view of the reserved tag, resolved with the VM overlay off |
| window | one bounded page of the candidate stream, plus its global position |
| mapping timeline | saved segments over foreground milliseconds, each binding a background file or silence |
| A/P/B | the segment start, the alignment offset, and the segment end |
| alignment | the anchor pair that maps a foreground position to a background position |

## Requirements

Each requirement is one observable behaviour. The acceptance criterion is
`WHEN <trigger>, THE SYSTEM SHALL <response>`; the `Rules:` line names the
register rows that hold it.

### FR-1 - A second, independent engine

WHEN Sub Audio is enabled, THE SYSTEM SHALL play the background file in a
process-wide engine that does not share transport, Virtual Media state, history
or progress writes with the foreground player.

Rules: `ENG-1`, `ENG-2`.

### FR-2 - Re-targetable controls

WHEN the control target is the background, THE SYSTEM SHALL drive that engine
with the same controls, gestures and shortcuts and SHALL mark the control bar
with the background frame.

WHEN Sub Audio starts without a saved preference, THE SYSTEM SHALL keep the
control target on the foreground; WHEN the auto-focus switch is on, THE SYSTEM
SHALL retarget it to Sub Audio.

Rules: `ENG-2`, `ENG-7`, `GATE-4`.

### FR-3 - Three independent axes

THE SYSTEM SHALL keep the subsystem switch (`enabled`), the user's gate
(`gateOpen`) and the apply scope separate, and SHALL treat a pair as in effect
only when all three allow it.

Rules: `GATE-1`, `GATE-2`, `GATE-3`.

### FR-4 - Candidate pool

WHEN the queue is resolved, THE SYSTEM SHALL page the 副音 workspace's own
scenario with the Virtual Media overlay off, keep the foreground file in the
stream, and exclude it only at selection time.

WHEN an explicit sync event runs (startup, workspace activation, a source or
sync-mode action, the explicit refresh, or a paired foreground source edit),
THE SYSTEM SHALL maintain the 副音 workspace's source rows according to its
source mode (reserved tag, foreground mirror, both, or custom) and its sync
mode (automatic or explicit refresh).

WHEN the 副音 queue is resolved or its position is saved, THE SYSTEM SHALL NOT
write its source rows or signal a queue refetch.

WHILE a synchronized source mode owns the 副音 rows, THE SYSTEM SHALL keep the
source list read-only and offer the mode menu (including switch-to-custom).

WHEN the user loads a scenario into 副音, THE SYSTEM SHALL copy its definition
and switch the source mode to custom.

THE SYSTEM SHALL persist the 副音 shuffle order on that scenario.

Rules: `POOL-5`, `POOL-10`, `POOL-11`, `POOL-12`, `POOL-13`, `POOL-14`,
`POOL-16`, `POOL-18`.

### FR-5 - Bounded window queue

WHEN the runtime queue is built, THE SYSTEM SHALL resolve one bounded window of
the candidate stream, anchor it by media key, and step by global position.

Rules: `POOL-3`, `POOL-4`.

### FR-6 - Mapping timeline

WHEN a foreground position is covered by saved segments, THE SYSTEM SHALL play
the active segment with the highest activation order; a disabled segment SHALL
be invisible.

Rules: `MAP-1`, `MAP-2`.

### FR-7 - A/P/B editor

WHEN the editor moves the playhead handle, THE SYSTEM SHALL change the
alignment offset and leave the A/B span unchanged; it SHALL freeze transport
while the editor is open.

Rules: `APB-1`, `APB-2`, `APB-4`.

### FR-8 - Automatic alignment

WHEN a background file first opens, THE SYSTEM SHALL derive the anchor from the
two real durations and SHALL NOT persist a default alignment mode.

Rules: `ALIGN-1`, `ALIGN-2`.

### FR-9 - Two-axis progress lock

THE SYSTEM SHALL treat the seek link and the lock level as separate axes, and
SHALL mirror transport and position only on the combinations the policy allows.

Rules: `LOCK-1`, `LOCK-2`, `LOCK-3`.

### FR-10 - Cross-video switches and the VM boundary

THE SYSTEM SHALL keep the list-item switch and the Virtual Media segment switch
independent, and SHALL NOT merge the candidate pool through Virtual Media rules.

Rules: `VM-1`, `VM-2`, `VM-3`.

### FR-11 - Volume ducking

WHEN the pair is active, THE SYSTEM SHALL scale the foreground and the
background by their own percentages of one master, with independent mutes.

Rules: `VOL-1`, `VOL-2`.

### FR-12 - Fake cut coexistence

WHEN a fake cut owns the current media, THE SYSTEM SHALL pause Sub Audio for
that media under every scope and SHALL resume it only if it was sounding.

Rules: `CUT-1`, `CUT-2`.

### FR-13 - One surface, two instances

WHEN a scenario surface is opened for 副音, THE SYSTEM SHALL render the same
queue / sources / browse / preview / search pages as the foreground, restricted
only by the instance's capability policy (an explicit closed list, parity when
empty).

WHEN the 副音 queue shows a row, THE SYSTEM SHALL mark the file the engine is
actually sounding and SHALL drive the background transport on a tap.

Rules: `POOL-15`, `POOL-17`.

### FR-14 - Picture layouts

WHEN the 副音 picture layout is fullscreen, THE SYSTEM SHALL keep the
foreground picture geometry unchanged and draw the 副音 picture over the whole
area while the display target is 副音.

WHEN the layout is picture-in-picture, THE SYSTEM SHALL draw the 副音 picture
in an anchored window sized by its percent.

WHEN the layout is split, THE SYSTEM SHALL tile the area with the foreground
share and the 副音 remainder along the chosen axis.

WHEN a pane has no picture to show, THE SYSTEM SHALL degrade to one picture
instead of reserving an empty window.

Rules: `LAY-1`, `LAY-2`, `LAY-3`, `LAY-4`, `LAY-5`, `LAY-6`, `LAY-7`.

### FR-15 - Surface changes reach the runtime

WHEN the shared queue surface changes the 副音 scenario's order or definition,
THE SYSTEM SHALL refresh the shuffle/repeat mirror and reload the runtime
window in the new order around the playing file.

WHEN any surface toggles the 副音 picture, THE SYSTEM SHALL use the one
layout-aware action (fullscreen flips the display target; pip/split toggle the
floating pane).

Rules: `FIX-10`, `FIX-11`.

### FR-16 - One runtime, bounded and panel-independent

WHEN Sub Audio plays or moves, THE SYSTEM SHALL keep the store + pool as its
sole queue and transport engine and SHALL book its scenario position through
the explicit helper.

WHEN Sub Audio steps or jumps, THE SYSTEM SHALL read at most one scenario page;
WHEN the Sub Audio queue panel closes, THE SYSTEM SHALL keep the engine playing
the same file.

Rules: `FIX-12`, `POOL-19`, `POOL-20`.

## Non-goals

- A second video window or a second history writer.
- Writing shuffle order into the shared tag view.
- Persisting an alignment mode as a default.
- Driving an uncommanded foreground episode skip from the background.
- Fabricating a duration when a probe fails.
